import Foundation
import JavaScriptCore

/// 重排 HTML 进 WebView 之前的公式修补。逻辑只写在 MathRepair.js 一处（阅读器页面、导出 HTML、网页版都用它），
/// 这里用 JavaScriptCore 跑同一份脚本：公式里的 `<` 必须在浏览器解析 HTML 之前转义，进了 DOM 就晚了。
enum MathRepair {
    static let source: String? = {
        let bundle = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        for c in [bundle.appendingPathComponent("MathRepair.js"), bundle.appendingPathComponent("Seed/MathRepair.js")] {
            if let data = try? Data(contentsOf: c), let s = String(data: data, encoding: .utf8) { return s }
        }
        return nil
    }()

    /// 失败时原样返回：修补不了也不能让阅读页打不开。
    static func repairHTML(_ html: String) -> String {
        guard let source, let context = JSContext() else { return html }
        context.evaluateScript(source)
        guard context.exception == nil,
              let fn = context.objectForKeyedSubscript("FLMath")?.objectForKeyedSubscript("repairHTML"),
              let result = fn.call(withArguments: [html]),
              context.exception == nil,
              result.isString,
              let repaired = result.toString() else { return html }
        return repaired
    }
}
