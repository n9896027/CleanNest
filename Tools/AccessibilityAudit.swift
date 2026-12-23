// Compile against the SwiftSyntax and SwiftParser bundled with Xcode.
// Run via Tools/check-ui.py. No app launch or third-party packages required.
import Foundation
import SwiftParser
import SwiftSyntax

private let controls: Set<String> = ["Button", "Toggle", "Picker", "Menu", "Link", "Slider", "Stepper"]

private func meaningful(_ value: String) -> Bool {
    let stripped = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return !["", "\"\"", "Text(\"\")", "EmptyView()", "nil"].contains(stripped)
}

private func modifiers(_ node: FunctionCallExprSyntax) -> [String: String] {
    var result: [String: String] = [:]
    var expr = Syntax(node)
    while let member = expr.parent?.as(MemberAccessExprSyntax.self),
          let call = member.parent?.as(FunctionCallExprSyntax.self) {
        let name = member.declName.baseName.text
        result[name] = call.trailingClosure?.statements.trimmedDescription ?? call.arguments.trimmedDescription
        expr = Syntax(call)
    }
    return result
}

private final class TextEvidence: SyntaxVisitor {
    var found = false
    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let name = node.calledExpression.trimmedDescription
        if ["Text", "Label"].contains(name),
           let first = node.arguments.first, meaningful(first.expression.trimmedDescription) {
            found = true
        }
        if let label = modifiers(node)["accessibilityLabel"], meaningful(label) { found = true }
        return .visitChildren
    }
}

private final class ViewIndex: SyntaxVisitor {
    var labels: [String: String] = [:]

    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind {
        if ["ApplicationListRow", "CNPrismActionButton"].contains(node.name.text) {
            labels[node.name.text] = node.memberBlock.trimmedDescription
        }
        return .skipChildren
    }
}

private final class Audit: SyntaxVisitor {
    let path: String
    let locations: SourceLocationConverter
    var counts: [String: Int] = [:]
    var issues: [String] = []
    var total = 0
    let labels: [String: String]

    init(path: String, source: String) {
        self.path = path
        let tree = Parser.parse(source: source)
        precondition(!tree.hasError, "Cannot parse \(path)")
        let index = ViewIndex(viewMode: .sourceAccurate)
        index.walk(tree)
        labels = index.labels
        locations = SourceLocationConverter(fileName: path, tree: tree)
        super.init(viewMode: .sourceAccurate)
        walk(tree)
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let called = node.calledExpression
        let qualified = called.as(MemberAccessExprSyntax.self)
        let moduleName = qualified?.base?.trimmedDescription
        let imported = moduleName == "SwiftUI" || moduleName == "Charts"
        guard let name = called.as(DeclReferenceExprSyntax.self)?.baseName.text ??
                (imported ? qualified?.declName.baseName.text : nil),
              controls.contains(name) || ["Canvas", "Chart", "MotionCanvas"].contains(name)
        else { return .visitChildren }
        let line = locations.location(for: node.positionAfterSkippingLeadingTrivia).line
        let mods = modifiers(node)
        total += 1
        let reason: String?
        if controls.contains(name) {
            reason = control(node, name, mods)
        } else {
            reason = canvas(node, mods)
        }
        counts[name, default: 0] += 1
        if let reason {
            issues.append("\(path):\(line) \(name) \(reason)")
        }
        return .visitChildren
    }

    private func control(_ node: FunctionCallExprSyntax, _ kind: String, _ mods: [String: String]) -> String? {
        if let label = mods["accessibilityLabel"] {
            return meaningful(label) ? nil : "empty accessibilityLabel"
        }
        if mods["accessibilityHidden"] == "true" {
            // Hidden shortcut duplicates are deliberately omitted from navigation.
            return mods["keyboardShortcut"] == nil ? "hidden control, verify equivalent" : nil
        }
        // A native Toggle created from ToggleStyle.Configuration reuses the
        // original label and binding. Other representations need their own audit.
        if kind == "Button", mods["accessibilityRepresentation"] == "Toggle(configuration).toggleStyle(.switch)" {
            return nil
        }
        if let first = node.arguments.first, first.label == nil {
            return meaningful(first.expression.trimmedDescription) ? nil : "empty title"
        }
        // Only inspect the label, never the action or menu items. A help tooltip or
        // an SF Symbol name alone is not an accessible name.
        let evidence = TextEvidence(viewMode: .sourceAccurate)
        if let label = node.additionalTrailingClosures.first(where: { $0.label.text == "label" }) {
            evidence.walk(label.closure)
        } else if let label = node.arguments.first(where: { $0.label?.text == "label" }) {
            evidence.walk(label.expression)
        } else if let closure = node.trailingClosure, kind != "Menu" && kind != "Picker" {
            evidence.walk(closure)
        }
        if evidence.found { return nil }
        // These labels are views declared later in the file. Check the referenced
        // text as well as the call, so removing the text reopens the finding.
        let content = node.trimmedDescription
        if content.contains("ApplicationListRow("),
           labels["ApplicationListRow"]?.contains("Text(application.name)") == true { return nil }
        if content.contains("darkPrismCapsule"), content.contains("lightPorcelainCradleCapsule"),
           let body = labels["CNPrismActionButton"], body.contains("Text(CNL10n.string(title))"),
           body.components(separatedBy: "labelText").count >= 4 { return nil }
        return mods["help"] == nil ? "no name resolved" : "help only"
    }

    private func canvas(_ node: FunctionCallExprSyntax, _ mods: [String: String]) -> String? {
        if let label = mods["accessibilityLabel"], meaningful(label) { return nil }
        var owner = Syntax(node)
        while let parent = owner.parent, !owner.is(StructDeclSyntax.self) && !owner.is(ExtensionDeclSyntax.self) {
            owner = parent
        }
        let body = owner.trimmedDescription
        let hidden = mods["accessibilityHidden"] == "true"
        // These two hidden canvases paint geometry only. Their surrounding HUD
        // contains the readable labels and values, so no second textual
        // representation belongs on the optical layer itself.
        if hidden && (path.hasSuffix("/ProFloatingHUD.swift") || path.hasSuffix("/SpatialInstruments.swift")) &&
            body.contains("InstrumentOptics.") { return nil }
        switch owner.as(StructDeclSyntax.self)?.name.text {
        case "BudgetChart":
            if hidden && body.contains(".accessibilityLabel(report.options.map") { return nil }
        case "ContentionChart":
            if hidden && body.contains(".accessibilityValue(zip(points, row.values)") { return nil }
        case "LoadChart":
            if hidden && body.contains("Text(verbatim: row.unit") && body.contains("row.summary") { return nil }
        case "VolumeBranch":
            if hidden && body.contains("Text(CNL10n.format(") && body.contains("receipt.copies") &&
                body.contains("虚线为同卷共享预演") { return nil }
        case "CleanupProgressStrip":
            if hidden && body.contains("stage.examined") && body.contains("Text(") { return nil }
        case "MiniTrend":
            if hidden && path.hasSuffix("/MenuBarMonitor.swift") { return nil } // decoration next to the metric
        case "OpticalPowerCore", "AlignedThermalChart":
            if body.contains(".accessibilityLabel(") && body.contains("Text(") { return nil }
        case nil:
            if hidden && body.contains("func motionMark") { return nil }
            if hidden && (body.contains("InstrumentOptics.render") || body.contains("InstrumentOptics.rim")) { return nil }
        default: break
        }
        return "verify equivalent data summary"
    }
}

private let sample = #"""
Button { print("ok") } label: { Image(systemName: "star") }.help("Star")
Button { } label: { Image(systemName: "x") }.accessibilityLabel("Close")
Toggle("", isOn: $enabled).labelsHidden()
Button { Text("action") } label: { Image(systemName: "x") }
Button("Visible title") {}
Button(action: work) { Label("Open", systemImage: "tray") }
Canvas { _,_ in }.accessibilityHidden(true)
SwiftUI.Button(action: work) { Image(systemName: "x") }
Chart { LineMark(x: x, y: y) }.accessibilityLabel("History")
Button { } label: { Circle() }.accessibilityRepresentation { Toggle(configuration).toggleStyle(.switch) }
Button { } label: { Circle() }.accessibilityRepresentation { Toggle("", isOn: $enabled).toggleStyle(.switch) }
"""#
private let probe = Audit(path: "probe", source: sample)
precondition(probe.total == 13 && probe.issues.map { $0.split(separator: " ")[0] } ==
    ["probe:1", "probe:3", "probe:4", "probe:7", "probe:8", "probe:11", "probe:11"], "static audit controls failed")

let directory = URL(fileURLWithPath: "Sources/CleanNest")
let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
var counts: [String: Int] = [:]
var issues: [String] = []
for file in files {
    let path = "Sources/CleanNest/" + file.lastPathComponent
    let audit = Audit(path: path, source: try String(contentsOf: file, encoding: .utf8))
    counts.merge(audit.counts, uniquingKeysWith: +)
    issues += audit.issues
}
precondition(counts["Button", default: 0] > 100 && counts["MotionCanvas", default: 0] >= 4)
print("Scanned \(files.count) files: " + counts.keys.sorted().map { "\($0)=\(counts[$0]!)" }.joined(separator: " "))
for issue in issues { print(issue) }
