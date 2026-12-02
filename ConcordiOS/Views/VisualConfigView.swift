import SwiftUI

// MARK: - Visual config (FlClash: lib/views/profiles/visual.dart)
// The same three rows as upstream: node sources, a new custom
// subscription, and the local proxies. Upstream has no "当前配置"
// summary section, so this page has none either.

struct VisualConfigView: View {
    @StateObject private var customStore = CustomSubscriptionStore()
    @State private var createdSubscriptionID: UUID?
    @State private var showCreatedEditor = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    NodeSourcesView().modifier(FullScreenDragBack())
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(ConcordTheme.accent)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("节点来源").font(.body)
                            Text("看每个节点来自哪个订阅")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                Button {
                    let created = customStore.create(name: "未命名自定义订阅")
                    createdSubscriptionID = created.id
                    showCreatedEditor = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.badge.gearshape")
                            .foregroundStyle(ConcordTheme.accent)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("添加自定义配置").font(.body)
                                .foregroundStyle(.primary)
                            Text("新建一套分组 / 提供方 / 规则，可视化编辑")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(UpstreamInkButtonStyle())
                NavigationLink {
                    CustomProxiesView().modifier(FullScreenDragBack())
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "server.rack")
                            .foregroundStyle(ConcordTheme.accent)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("代理").font(.body)
                            Text("本地节点：加入哪个分组、改节点参数")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            } header: {
                Text("可视化配置")
            } footer: {
                Text("可视化编辑的是「自定义订阅」里的数据。")
                    .font(.footnote)
            }
        }
        // v0.2.66: tab-bar clearance for pushed pages
        .contentMargins(.bottom, ConcordTheme.pushedPageClearance)
        // v0.2.192 (V2/V3): the page-wide .font(.footnote) that
        // shrank every row to 13pt is gone (row titles are 17pt
        // body now), and the bar is .upstreamNavBar like the
        // other Tools/Profiles sub-pages (circular icon-only
        // back button + 17pt title) instead of the system
        // blue "< 返回" text button.
        .upstreamNavBar(title: "可视化配置")
        .navigationDestination(isPresented: $showCreatedEditor) {
            if let createdSubscriptionID {
                CustomSubscriptionEditorView(subscriptionID: createdSubscriptionID).concordNavBarBackground()
            }
        }
    }
}
