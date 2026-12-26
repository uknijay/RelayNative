import SwiftUI
import RelayCore

struct ConsoleTile: View {
    let console: XHomeConsole

    private enum Model {
        case seriesS, seriesX, other

        init(_ type: String?) {
            switch (type ?? "").lowercased().filter(\.isLetter) {
            case "xss", "seriess", "xboxseriess", "lockhart": self = .seriesS
            case "xsx", "seriesx", "xboxseriesx", "anaconda": self = .seriesX
            default: self = .other
            }
        }

        var title: String {
            switch self {
            case .seriesS: "Xbox Series S"
            case .seriesX: "Xbox Series X"
            case .other: "Xbox console"
            }
        }
    }

    var body: some View {
        let detected = Model(console.consoleType)
        let name = console.name.lowercased()
        let model: Model = detected != .other ? detected :
            name.contains("xbox series s") ? .seriesS :
            name.contains("xbox series x") ? .seriesX : .other
        VStack(spacing:8) {
            ZStack {
                RoundedRectangle(cornerRadius:14)
                    .fill(Color.mint.opacity(0.10))
                    .frame(height:112)
                switch model {
                case .seriesS:
                    RoundedRectangle(cornerRadius:5)
                        .fill(.white.gradient)
                        .frame(width:52,height:82)
                        .overlay(alignment:.top) {
                            Circle().fill(Color(white:0.12)).frame(width:35).padding(.top,8)
                        }
                        .shadow(radius:8,y:4)
                case .seriesX:
                    RoundedRectangle(cornerRadius:4)
                        .fill(Color(white:0.18).gradient)
                        .frame(width:49,height:88)
                        .overlay(alignment:.top) {
                            Capsule().fill(.mint.opacity(0.65)).frame(width:34,height:3).padding(.top,4)
                        }
                        .shadow(radius:8,y:4)
                case .other:
                    Image(systemName:"gamecontroller.fill").font(.system(size:39)).foregroundStyle(.mint)
                }
            }.accessibilityHidden(true)
            Text(console.name).font(.headline).lineLimit(1)
            Text(model == .other ? (console.consoleType ?? model.title) : model.title)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth:.infinity)
        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
        .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(.quaternary) }
        .contentShape(RoundedRectangle(cornerRadius:18))
    }
}
