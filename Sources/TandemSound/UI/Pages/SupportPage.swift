// Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.

import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Why and what for. The addresses are one step further, in a sheet.
struct SupportPage: View {
    let settings: Settings
    @UIState private var showsNetworks = false
    @Environment(\.palette) private var palette

    private var coffee: Push { Push(title: L("Buy me a coffee"), isMain: true) { showsNetworks = true } }

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "cup.and.saucer")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(palette.onText.color)
                .frame(width: Metrics.bigSign, height: Metrics.bigSign)
                .background(palette.onFill, in: Circle())
                .accessibilityHidden(true)
                .padding(.top, 40)
            Text(verbatim: L("Coffee for the developer"))
                .font(.system(size: 23, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 20)
            Text(verbatim: L("I made an app that lets two people listen to one thing. I drink my coffee alone, though."))
                .font(.system(size: 14))
                .lineSpacing(4)
                .padding(.top, 14)
            Text(verbatim: L("Tandem Sound is free: no subscriptions, no ads, no paid features, and I want to keep it that way. If it has saved your evening from an argument about whose headphones matter more, buy me a coffee. I promise to drink it without a sound."))
                .font(.system(size: 13))
                .lineSpacing(4)
                .foregroundStyle(palette.secondary.color)
                .padding(.top, 12)
            PushButton(push: coffee, height: Metrics.bar).frame(width: max(Metrics.field.width, coffee.width + Metrics.buttonAir)).padding(.top, 24)
            Text(verbatim: L("If not, that is fine: everything works anyway. I will just sigh, into the left channel only."))
                .font(.system(size: 12))
                .lineSpacing(3)
                .foregroundStyle(palette.secondary.color)
                .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: Metrics.words)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showsNetworks) {
            Themed(settings: settings) { SupportSheet { showsNetworks = false } }
        }
    }
}

/// First the network, then its address. Both steps take the same room.
struct SupportSheet: View {
    let close: () -> Void
    @UIState private var network: SupportNetwork?
    @Environment(\.palette) private var palette

    init(network: SupportNetwork? = nil, close: @escaping () -> Void) {
        self.close = close
        _network = UIState(initialValue: network)
    }

    var body: some View {
        SheetFace(title: network.map { $0.coins.joined(separator: ", ") } ?? L("Which network shall I pour it in?")) {
            ZStack(alignment: .top) {
                list.opacity(network == nil ? 1 : 0).disabled(network != nil).accessibilityHidden(network != nil)
                AddressStep(network: network).opacity(network == nil ? 0 : 1).disabled(network == nil).accessibilityHidden(network == nil)
            }
            SheetBar(buttons: [Push(title: L("Back"), isReady: network != nil) { network = nil }, Push(title: L("Done"), shortcut: .cancelAction, action: close)])
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(verbatim: L("Choose the same network as in your wallet.")).font(.system(size: 13)).foregroundStyle(palette.secondary.color).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                ForEach(SupportNetwork.all) { item in
                    Button { network = item } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: item.name).font(.system(size: 13.5, weight: .semibold))
                                Text(verbatim: item.coins.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(palette.secondary.color)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
        }
    }

    private struct RowButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

        private struct Face: View {
            let configuration: Configuration
            @Environment(\.palette) private var palette
            @UIState private var isHovered = false

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                configuration.label
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: Metrics.network)
                    .background((configuration.isPressed ? palette.buttonPressed : isHovered ? palette.buttonHover : palette.button).color, in: shape)
                    .overlay { if palette.increased { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
                    .contentShape(shape)
                    .onHover { isHovered = $0 }
            }
        }
    }
}

private struct AddressStep: View {
    /// Nil: only the room it will take.
    let network: SupportNetwork?
    @UIState private var isCopied = false
    @UIState private var forget: Task<Void, Never>?
    @Environment(\.palette) private var palette

    var body: some View {
        let words = [L("Copy address"), L("Copied, thank you!")]
        VStack(spacing: 12) {
            Text(verbatim: L("Network: %@", network?.name ?? "")).font(.system(size: 13)).foregroundStyle(palette.secondary.color).frame(maxWidth: .infinity, alignment: .leading)
            QRPicture(text: network?.address)
            Text(verbatim: network?.address ?? "")
                .font(.system(size: 12.5, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: Metrics.input)
                .background(palette.field.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                // An address is written from left to right in every language.
                .environment(\.layoutDirection, .leftToRight)
            PushButton(push: Push(symbol: isCopied ? "checkmark" : "doc.on.doc", title: words[isCopied ? 1 : 0], action: copy))
                .frame(width: max(Metrics.field.width, (words.map { Fit.width($0) }.max() ?? 0) + Metrics.buttonSign + Metrics.buttonEdges + Metrics.buttonAir))
            Steady(network.map(warning) ?? "", others: SupportNetwork.all.map(warning)).font(.system(size: 12)).lineSpacing(1).foregroundStyle(palette.secondary.color).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func warning(_ network: SupportNetwork) -> String {
        let coins = network.coins.formatted(.list(type: .or).locale(Loc.locale))
        let warning = L("Send only %1$@ and only over the %2$@ network. A transfer over another network cannot be returned.", coins, network.shortName)
        guard let note = network.note else { return warning }
        return warning + Fmt.betweenSentences + L(note)
    }

    private func copy() {
        guard let network else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(network.address, forType: .string)
        isCopied = true
        forget?.cancel()
        forget = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { isCopied = false }
        }
    }
}

/// Dark on white in every theme, with the empty margin the scanners need.
private struct QRPicture: View {
    let text: String?
    @Environment(\.palette) private var palette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            if let text, let image = QRCode.image(for: text) {
                Image(nsImage: image).resizable().interpolation(.none).antialiased(false)
            }
        }
        .frame(width: Metrics.code, height: Metrics.code)
        .padding(16)
        .background(Color.white, in: shape)
        .overlay { if !palette.look.isDark { shape.strokeBorder(palette.line.color, lineWidth: 1) } }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(verbatim: L("QR code with the address")))
    }
}

@MainActor
enum QRCode {
    private static var ready: [String: NSImage] = [:]

    static func image(for text: String) -> NSImage? {
        if let image = ready[text] { return image }
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(text.utf8)
        generator.correctionLevel = "M"
        let colors = CIFilter.falseColor()
        colors.inputImage = generator.outputImage
        colors.color0 = CIColor(red: 0x14 / 255, green: 0x10 / 255, blue: 0x3A / 255)
        colors.color1 = CIColor.white
        guard let output = colors.outputImage, let picture = CIContext().createCGImage(output, from: output.extent) else { return nil }
        let image = NSImage(cgImage: picture, size: output.extent.size)
        ready[text] = image
        return image
    }
}
