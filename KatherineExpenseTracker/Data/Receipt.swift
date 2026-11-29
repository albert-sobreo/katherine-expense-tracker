import SwiftUI
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
import PhotosUI
#if os(iOS)
import UIKit
#endif

/// Receipt photos: shrunk to a phone-screen size and saved as JPEG on the entry, so iCloud stays light.
nonisolated enum Receipt {
    /// Longest side of a saved receipt, in pixels. Sharp enough to read small print.
    static let maxPixels = 1600

    /// Any image data (HEIC, PNG, JPEG) to a smaller JPEG, turned upright. Nil if it isn't an image.
    static func compress(_ data: Data, maxPixels: Int = Receipt.maxPixels, quality: Double = 0.72) -> Data? {
        guard let image = cgImage(data, maxPixels: maxPixels) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// Decodes at most `maxPixels` on the longest side, upright. Cheap enough for thumbnails.
    static func cgImage(_ data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    #if os(iOS)
    static var canTakePhoto: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    #else
    static var canTakePhoto: Bool { false }
    #endif
}

/// A receipt shown at a given size, decoded once.
struct ReceiptImage: View {
    let data: Data
    var maxPixels = 300
    var fill = true
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Color.white.opacity(0.08)
            }
        }
        .task(id: data) {
            let d = data, px = maxPixels
            image = await Task.detached { Receipt.cgImage(d, maxPixels: px) }.value
        }
    }
}

/// The RECEIPT section of an entry: label, Replace, and a large photo card that opens full screen.
struct ReceiptCard: View {
    let data: Data
    var onOpen: () -> Void
    var onReplace: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Receipt")
                Spacer()
                if let onReplace {
                    Button("Replace", action: onReplace)
                        .font(.outfit(13, .medium))
                        .foregroundStyle(p.fg)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            Button(action: onOpen) {
                ReceiptImage(data: data, maxPixels: 900, fill: false)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .frame(height: 236)
                    .background(Color(hex: "#2A222B"))
                    .clipShape(.rect(cornerRadius: 18))
                    .overlay(alignment: .bottomTrailing) {
                        Label("Tap to zoom", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.outfit(12, .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(Color(hex: "#0C090C").opacity(0.7), in: .capsule)
                            .padding(12)
                    }
                    .contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open receipt photo full screen")
        }
    }
}

/// Full-screen look at a receipt, with Replace and Remove.
struct ReceiptViewer: View {
    let data: Data
    var onReplace: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ReceiptImage(data: data, maxPixels: Receipt.maxPixels, fill: false)
                .scaleEffect(zoom * pinch)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { v, s, _ in s = v.magnification }
                        .onEnded { v in zoom = min(4, max(1, zoom * v.magnification)) }
                )
                .onTapGesture(count: 2) { withAnimation(.spring(response: 0.3)) { zoom = zoom > 1 ? 1 : 2 } }
                .padding(.vertical, 60)
        }
        .overlay(alignment: .top) {
            HStack(spacing: 10) {
                if let onRemove {
                    pill("Remove", icon: "trash", tint: Color(hex: "#F87171")) { onRemove(); dismiss() }
                }
                if let onReplace {
                    pill("Replace", icon: "camera") { dismiss(); onReplace() }
                }
                Spacer()
                pill("Done", icon: nil) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .preferredColorScheme(.dark)
    }

    private func pill(_ title: String, icon: String?, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(title).font(.outfit(14, .semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 14).frame(height: 38)
            .background(.white.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Loads a picked photo or camera shot, shrunk, into `receipt`.
struct ReceiptPicker: ViewModifier {
    @Binding var receipt: Data?
    @Binding var choosing: Bool
    @Binding var shooting: Bool
    @State private var item: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $choosing, selection: $item, matching: .images)
            .onChange(of: item) { _, picked in
                guard let picked else { return }
                Task {
                    if let raw = try? await picked.loadTransferable(type: Data.self) {
                        let small = await Task.detached { Receipt.compress(raw) }.value
                        if let small { withAnimation(.spring(response: 0.3)) { receipt = small } }
                    }
                    item = nil
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $shooting) {
                CameraPicker { raw in
                    Task {
                        let small = await Task.detached { Receipt.compress(raw) }.value
                        if let small { withAnimation(.spring(response: 0.3)) { receipt = small } }
                    }
                }
                .ignoresSafeArea()
            }
            #endif
    }
}

extension View {
    func receiptPicker(_ receipt: Binding<Data?>, choosing: Binding<Bool>, shooting: Binding<Bool>) -> some View {
        modifier(ReceiptPicker(receipt: receipt, choosing: choosing, shooting: shooting))
    }
}

#if os(iOS)
/// The system camera, for snapping a receipt.
struct CameraPicker: UIViewControllerRepresentable {
    var onShot: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                parent.onShot(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif
