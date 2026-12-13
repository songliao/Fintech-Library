import SwiftUI
import PDFKit
import UIKit

/// PDF 首页缩略图：内存 + 本机 Caches 两级缓存（不进 iCloud）。
actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let memory = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    private var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// pixelWidth 取档位（96/192/384），同一篇文献只渲染少数几次
    func image(for pdf: URL, docId: String, signature: String, pixelWidth: CGFloat) async -> UIImage? {
        let bucket = [96, 192, 384].first { CGFloat($0) >= pixelWidth } ?? 384
        let safe = docId.replacingOccurrences(of: "/", with: "_")
        let key = "\(safe)-\(signature)-\(bucket)"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let file = dir.appendingPathComponent(key + ".png")
        if let raw = try? Data(contentsOf: file), let img = UIImage(data: raw) {
            memory.setObject(img, forKey: key as NSString)
            return img
        }
        if let task = inflight[key] { return await task.value }
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            guard let page = PDFDocument(url: pdf)?.page(at: 0) else { return nil }
            let w = CGFloat(bucket)
            return page.thumbnail(of: CGSize(width: w, height: w * 1.32), for: .cropBox)
        }
        inflight[key] = task
        let img = await task.value
        inflight[key] = nil
        if let img {
            memory.setObject(img, forKey: key as NSString)
            try? img.pngData()?.write(to: file, options: .atomic)
        }
        return img
    }
}

/// 文献首页缩略图（高宽比 1.32），替代通用文件图标。
/// 没有 PDF（或尚未渲染）时画原型同款的简化封面。
struct DocThumb: View {
    @Environment(LibraryStore.self) private var store
    let doc: Doc
    var width: CGFloat
    /// 顶部主题色条（原型 cover(..., {color:1})）
    var colorBand = false
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        let h = (width * 1.32).rounded()
        ZStack(alignment: .top) {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
            if colorBand, let t = store.topics(of: doc).first {
                Rectangle().fill(t.color).frame(height: max(2, h * 0.035))
            }
        }
        .frame(width: width, height: h)
        .background(Color(hex: 0xFFFFFF))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.black.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: 3, y: 2)
        .task(id: "\(doc.id)|\(width)") { await load() }
        .accessibilityHidden(true)
    }

    private func load() async {
        let url = store.pdfURL(doc.id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let sig = "\(store.fileSize(doc.id))"
        image = await ThumbnailCache.shared.image(for: url, docId: doc.id, signature: sig, pixelWidth: width * scale)
    }

    private var placeholder: some View {
        let pad = (width * 0.09).rounded()
        let fs = max(4, width * 0.075)
        let gap = max(2, (width * 0.035).rounded())
        return VStack(spacing: gap) {
            Text(doc.title.count > 60 ? String(doc.title.prefix(58)) + "…" : doc.title)
                .font(.system(size: fs, weight: .bold, design: .serif))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: 0x1D1D1F))
            Text(doc.authors.prefix(2).joined(separator: ", "))
                .font(.system(size: fs * 0.62))
                .foregroundStyle(Color(hex: 0x666666))
                .lineLimit(1)
            VStack(spacing: gap) {
                line(0.7); line(0.6)
            }
            HStack(alignment: .top, spacing: width * 0.06) {
                VStack(spacing: gap) { ForEach(0..<7, id: \.self) { _ in line(1) } }
                VStack(spacing: gap) { ForEach(0..<7, id: \.self) { _ in line(1) } }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, pad)
        .padding(.top, pad)
    }

    private func line(_ ratio: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color(hex: 0xD6D6D6))
            .frame(height: max(1, width * 1.32 * 0.022))
            .frame(maxWidth: .infinity)
            .scaleEffect(x: ratio, anchor: .center)
    }
}
