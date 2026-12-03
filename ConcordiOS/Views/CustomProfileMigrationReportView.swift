import SwiftUI

// MARK: - Migration report sheet (v0.2.249, S-P11)
//
// The one-time migration of the old custom subscriptions
// (CustomProfileMigration.migrateAll, run in ConcordiOSApp.init)
// used to report only to a diagnostics heartbeat log line: a
// failed or warned item was invisible to the user, and a failure
// never retried. This sheet shows the run once, on the first
// launch after it: totals, the top-level error when the file
// could not be read at all, and every item with its warnings /
// failure reason — including the exitTargets note (S-N8: custom-profile
// exit targets now resolve at activation via the build step; the
// module-policy half rides the extension overlay build) and the
// lost-content rule-provider warning (S-P10),
// which travel here as ordinary migration warnings. Failed
// items retry automatically on the next launch; the old file is
// never deleted.

struct CustomProfileMigrationReportView: View {
    let report: CustomProfileMigrationReport

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("迁移结果") {
                    HStack {
                        Text("共迁移")
                        Spacer()
                        Text("\(report.total) 项")
                    }
                    HStack {
                        Text("成功")
                        Spacer()
                        Text("\(report.clean) 项")
                    }
                    HStack {
                        Text("有提醒")
                        Spacer()
                        Text("\(report.warned) 项")
                            .foregroundStyle(report.warned > 0 ? .orange : Color(.label))
                    }
                    HStack {
                        Text("失败")
                        Spacer()
                        Text("\(report.failed) 项")
                            .foregroundStyle(report.failed > 0 ? .red : Color(.label))
                    }
                    if let error = report.topLevelError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                if !report.items.isEmpty {
                    Section("逐项") {
                        ForEach(Array(report.items.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.sourceName)
                                        .font(.body)
                                        .foregroundStyle(Color(.label))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(statusText(item.status))
                                        .font(.footnote)
                                        .foregroundStyle(statusColor(item.status))
                                }
                                if let error = item.error {
                                    Text(error)
                                        .font(.footnote)
                                        .foregroundStyle(.red)
                                }
                                ForEach(item.warnings, id: \.self) { warning in
                                    Text("· \(warning)")
                                        .font(.footnote)
                                        .foregroundStyle(Color(.secondaryLabel))
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section {
                    Text("失败的订阅会在下次启动时自动重试；旧的自定义订阅文件已保留，不会被删除。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("旧自定义订阅迁移")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("知道了") { dismiss() }
                        .buttonStyle(UpstreamTintButtonStyle())
                }
            }
        }
        .formSheetChrome()
    }

    private func statusText(_ status: CustomProfileMigrationItemStatus) -> String {
        switch status {
        case .clean: return "成功"
        case .warned: return "有提醒"
        case .failed: return "失败"
        }
    }

    private func statusColor(_ status: CustomProfileMigrationItemStatus) -> Color {
        switch status {
        case .clean: return Color(.secondaryLabel)
        case .warned: return .orange
        case .failed: return .red
        }
    }
}
