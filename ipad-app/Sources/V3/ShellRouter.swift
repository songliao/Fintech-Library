import SwiftUI
import Observation

/// 现有「文献详情」页的呈现目标
struct DetailTarget: Identifiable, Hashable { var id: String }

/// iPad 侧栏导航（§4.1）：知识地图、文献矩阵、问书库、读写分屏
enum PadSection: String, CaseIterable, Identifiable {
    case atlas, matrix, ask, reader
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .atlas: return "Knowledge map"
        case .matrix: return "Matrix"
        case .ask: return "Ask library"
        case .reader: return "Read & note"
        }
    }
    var icon: String {
        switch self {
        case .atlas: return "point.3.connected.trianglepath.dotted"
        case .matrix: return "tablecells"
        case .ask: return "bubble.left"
        case .reader: return "rectangle.split.2x1"
        }
    }
}

/// iPhone 标签（§4.1）：整理、比较、书库；✨ FAB 进入问书库
enum PhoneTab: String, CaseIterable, Identifiable {
    case triage, compare, library
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .triage: return "Sort"
        case .compare: return "Compare"
        case .library: return "Library"
        }
    }
    var icon: String {
        switch self {
        case .triage: return "tray"
        case .compare: return "tablecells"
        case .library: return "books.vertical"
        }
    }
}

enum RelationFilter: String, CaseIterable, Identifiable {
    case all, cite, method, notes
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .all: return "All relations"
        case .cite: return "Citations"
        case .method: return "Same method"
        case .notes: return "My notes"
        }
    }
}

/// 新骨架的导航状态与现有功能入口（T-U1 / T-U12）
@MainActor
@Observable
final class ShellRouter {
    // iPad
    var section: PadSection = .atlas
    /// 侧栏「待整理」：在知识地图上打开待整理面板（替换检查器）
    var inboxOpen = false
    /// 侧栏主题行：在地图上聚焦该主题
    var focusTopic: String?
    /// G-01 竖屏时侧栏收起
    var sidebarOpen = false

    /// 地图上选中的文献（检查器内容）
    var selectedDoc: String?
    /// Dock 分段筛选（G-11）
    var relation: RelationFilter = .all
    /// 换主题后的手动选择（G-08）：docId → topicId，接受时按它归档
    var chosenTopic: [String: String] = [:]
    /// 「问它」限定的单篇范围（G-10）
    var askDoc: String? {
        didSet {
            guard let askDoc else { return }
            askScope = AskScope(type: .doc, ids: [askDoc])
            askSession = nil
        }
    }
    /// 问书库范围（G-24）与当前会话（T-D7）
    var askScope = AskScope(type: .all, ids: [])
    var askSession: AskSession?
    let askRun = AskRun()

    // iPhone
    var tab: PhoneTab = .triage
    /// 本次会话在 iPhone 卡堆里归档的篇数（清空态文案）
    var filedThisSession = 0
    var phoneAsk = false
    var phoneMap = false
    var libraryTopic: String?

    // G-07 搜索
    var searchText = ""
    var searchActive = false
    /// Dock 搜索按钮：让侧栏搜索框获得焦点
    var searchFocusTick = 0

    // 弹出层
    var showImportMenu = false
    var showSettings = false
    var showAddLink = false
    var showImporter = false

    // 现有功能（沿用原界面，T-U12）
    var detailTarget: DetailTarget?
    var pdfTarget: PDFTarget?
    var aiTarget: AITarget?

    func go(_ s: PadSection) {
        section = s
        searchActive = false
        if s != .atlas { inboxOpen = false }
        sidebarOpen = false
    }

    /// 检查器「问它」：进入问书库，范围限定为该文献
    func ask(about id: String) {
        askDoc = id
        go(.ask)
    }

    /// 读写页当前文献（iPad 读写分屏 / iPhone 读写页）
    var readerDoc: String?
    /// 读写页要定位的页码（来自搜索结果、矩阵 p.N 等）
    var readerPage: Int?
    var phoneReader = false

    /// 「阅读」：进入读写分屏（iPad）或读写页（iPhone）并打开该文献
    func read(_ id: String, page: Int? = nil) {
        detailTarget = nil
        readerDoc = id
        readerPage = page
        section = .reader
        searchActive = false
        inboxOpen = false
        sidebarOpen = false
        // iPhone：等其他全屏层（地图、问书库）收起后再出现
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            self.phoneReader = true
        }
    }

    func openDetail(_ id: String) {
        detailTarget = DetailTarget(id: id)
    }

    /// 关掉当前弹出的详情页后再打开全屏阅读器，避免两层模态冲突
    func openPDF(_ id: String, page: Int = 1) {
        detailTarget = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            self.pdfTarget = PDFTarget(id: id, page: page)
        }
    }

    func openAI(_ id: String, reformat: Bool = false) {
        detailTarget = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            self.aiTarget = AITarget(id: id, reformat: reformat)
        }
    }

    func returnToDetail(_ id: String) {
        pdfTarget = nil
        aiTarget = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            self.detailTarget = DetailTarget(id: id)
        }
    }
}
