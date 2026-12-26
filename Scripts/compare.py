"""Mac local Xbox comparison. Log counters only. Run with console IP and physical interface."""
import argparse, ipaddress, re, subprocess, time, csv, sys

parser = argparse.ArgumentParser()
parser.add_argument("console", type=ipaddress.IPv4Address)
parser.add_argument("interface")
parser.add_argument("--console6", type=ipaddress.IPv6Address)
parser.add_argument("--seconds", type=int, default=1800)
args = parser.parse_args()
host = str(args.console)
if not args.console.is_private or args.console.is_loopback:
    parser.error("Supply the LAN console address")

def read(*cmd):
    return subprocess.check_output(cmd, text=True)

writer = csv.writer(sys.stdout)
writer.writerow(["unix", "interface_rx_bytes", "xstream_udp_bytes", "other_console_udp_bytes",
                 "xstream_cpu_pct", "relay_main_cpu_pct", "ping_ms"])
start = time.monotonic()
for i in range(args.seconds):
    time.sleep(max(0, start+i-time.monotonic()))
    stamp = time.time()
    ping = subprocess.Popen(["ping","-c","1","-W","800",host], stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, text=True)
    rx = next((r[6] for r in map(str.split, read("netstat","-ibn").splitlines())
               if len(r)>6 and r[0]==args.interface and r[2].startswith("<Link")), "")
    udp = [0,0]
    index = 1
    for line in read("nettop","-m","udp","-n","-L","1","-J","interface,bytes_in,bytes_out").splitlines():
        if not line.startswith(("udp4 ","udp6 ")):
            index = 0 if line.startswith("XStreaming") else 1
        else:
            flow, iface, count, *_ = line.split(",")
            v6 = args.console6 and ("<->"+str(args.console6)+".") in flow
            if count.isdigit() and (v6 or "<->"+host+":" in flow or
                    (index==0 and iface in (args.interface,"bridge100") and "<->*:*" in flow)):
                udp[index] += int(count)
    cpu = [0.,0.]
    for row in read("ps","-axo","%cpu=,comm=").splitlines():
        pct, name = row.strip().split(None,1)
        if "/XStreaming.app/" in name: cpu[0]+=float(pct)
        if name.endswith("/RelayNative"): cpu[1]+=float(pct)
    reply = re.search(r"time=([0-9.]+)",ping.communicate()[0])
    writer.writerow([round(stamp,3),rx,*udp,*map(lambda x:round(x,1),cpu),reply[1] if reply else ""])
    sys.stdout.flush()
