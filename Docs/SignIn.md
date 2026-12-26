# Direct preview sign-in

This experimental branch uses Microsoft device authorization in a system browser. Relay never asks for the account password. The web fallback has its own session and does not share cookies with Direct.

1. Register a public client in a directory you control using [Microsoft Entra](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app). Choose an audience supporting personal Microsoft accounts. Enable public client flows under Authentication. No secret or redirect URI is required for the [device flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-device-code).
2. Choose **Direct · Preview** and enter the Application (client) ID only. Use an app you control. To bundle the public ID at build time, run `RELAY_CLIENT_ID=<uuid> Scripts/package.sh` with your UUID replacing the placeholder. Otherwise the ID is entered at launch and held in memory.
3. Choose **Sign in with Microsoft**. Follow the personal account link at https://www.microsoft.com/link, verify the application name and enter only the code shown in your own Relay window. Never share a code in chat.
4. If permission is granted, Relay requests Xbox user authorization, XSTS and an xHome region. The console list comes from the account. A transfer token is requested only if the service asks to connect. Access and refresh credentials remain in memory during this session. Local sign-out discards the session and does not revoke Microsoft consent.

App registration alone does not establish that Microsoft permits a third-party client to request Xbox scopes, the streaming audience or the console transfer token. These exchanges are based on observed client behavior. None have been verified with this app registration. If rejected, record only the failure stage and status code. Do not substitute identifiers from other apps.

Direct uses a separate WebKit WebRTC surface. Its simulated peer test covers generated video and a synthetic pad packet. Live controller polling, console authorization on the control channel and end-to-end playback remain unverified.
