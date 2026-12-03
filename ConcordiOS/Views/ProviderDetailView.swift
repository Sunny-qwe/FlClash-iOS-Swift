import SwiftUI

// MARK: - Provider detail (moved out of RulesView.swift, v0.2.249)
//
// One provider's full detail (provider.get). Unlike provider.list,
// the result carries `subscriptionInfo` when the provider is a
// subscription. A pushed page (upstream EditorPage) — no own
// NavigationStack, no 完成 button.
//
// Moved here when the RulesView live-rules page was deleted
// (v0.2.249 S-N1: upstream rs.2 has no standalone rules-in-force
// page — its rules.dart is the added-rules editor, which Swift
// already has as AddedRulesView): SettingsView's rule-provider
// preview still pushes this page, so the struct lives on.
struct ProviderDetailView: View {
    let provider: ConcordProviderInfo

    var body: some View {
        List {
            LabeledContent("名称", value: provider.name)
            LabeledContent("类型", value: provider.type)
            LabeledContent("传输", value: provider.vehicleType)
            LabeledContent("条目", value: "\(provider.count)")
            LabeledContent("路径", value: provider.path)
            if let updatedAt = provider.updatedAt {
                LabeledContent("更新于", value: Date(timeIntervalSince1970: TimeInterval(updatedAt)).formatted(date: .abbreviated, time: .shortened))
            }
            if let testUrl = provider.testUrl {
                LabeledContent("测速地址", value: testUrl)
            }
            if let expectedStatus = provider.expectedStatus {
                LabeledContent("期望状态码", value: expectedStatus)
            }
            if let behavior = provider.behavior {
                LabeledContent("行为", value: behavior)
            }
            if let format = provider.format {
                LabeledContent("格式", value: format)
            }
        }
        // v0.2.66: bottom clearance for the floating tab bar on pushed pages.
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        .contentMargins(.top, 40)
        .scrollContentBackground(.hidden)
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: provider.name)
    }
}
