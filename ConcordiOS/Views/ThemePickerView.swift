import SwiftUI

// MARK: - Theme picker (Settings -> 主题)
// Appearance (follow system / light / dark) + accent colour, from
// ThemeStore. The preview card at the top is a live miniature of
// the app's own design language (FlClash puts its live preview
// first too), so the change is visible before leaving the page.
// Changing either control saves immediately (ThemeStore.save) and
// the app root re-renders with the new scheme and tint.
//
// v0.2.159: sections, order and wording follow upstream theme.dart
// (live preview / 主题模式 / 纯黑模式 choice group / 主题色彩 /
// 配色风格 / 底栏 / 选项卡动画 / 液态玻璃 / 字体 / 文本缩放).
// Kept, restyled only: the teal + magenta presets, the inline
// 自定义颜色 picker, and the pure-black option (now a 标准/纯黑
// choice group, as upstream). The reset is a header icon, shown
// only when the colour is non-default, as upstream. No auto
// (follow-system) swatch: ThemeStore has no auto-accent concept
// to bind it to — flagged for the coordinator.

struct ThemePickerView: View {
    @EnvironmentObject private var themeStore: ThemeStore
    @EnvironmentObject private var fontStore: FontStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showResetConfirm = false
    /// The custom colour awaiting delete confirmation (upstream
    /// _handleDelete asks first; the old long-press menu deleted
    /// with no confirm).
    @State private var deletingCustomColor: String?

    /// FlClash defaultPrimaryColors (common/constant.dart:196-205)
    /// not covered by the 6 ThemeAccent presets: pink, red, yellow,
    /// grey. They are applied as a custom hex (ThemeStore's accent
    /// enum is owned by the store file), bringing the preset total
    /// to 10 — upstream's 8 plus the teal preset this app already
    /// shipped (kept, not removed) plus the magenta preset (#B86CA2,
    /// the video's rendered primary) added in v0.2.68.
    private static let extraPresets: [(label: String, hex: String)] = [
        ("粉色", "#FF2D55"),
        ("红色", "#FF383C"),
        ("黄色", "#FFCC00"),
        ("灰色", "#8E8E93"),
    ]

    /// True when the colour differs from upstream's default (blue
    /// + vivid style, no custom colours): the header reset icon in
    /// the 主题色彩 section only shows then.
    private var isNonDefaultColor: Bool {
        themeStore.accent != .blue
            || themeStore.customAccentHex != nil
            || !themeStore.customColors.isEmpty
            || themeStore.colorStyle != .vivid
    }

    /// The pure-black choice (upstream 纯黑模式 choice group):
    /// 0 = 标准， 1 = 纯黑.
    private var pureBlackChoice: Binding<Int> {
        Binding(
            get: { themeStore.pureBlack ? 1 : 0 },
            set: { themeStore.pureBlack = $0 == 1; themeStore.save() }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: "预览") {
                    ThemeLivePreview()
                        .padding(16)
                }

                footerSection(header: "主题模式", footer: "「跟随系统」时 App 跟随 iPhone 的深色 / 浅色设置自动切换。") {
                    ForEach(Array(ThemeAppearance.allCases.enumerated()), id: \.element) { index, appearance in
                        appearanceRow(appearance)
                        if index < ThemeAppearance.allCases.count - 1 {
                            UpstreamDivider()
                        }
                    }
                }

                footerSection(header: "纯黑模式", footer: "纯黑模式只在深色下生效：页面背景变纯黑，卡片变深灰。") {
                    Picker("纯黑模式", selection: pureBlackChoice) {
                        Text("标准").tag(0)
                        Text("纯黑").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(16)
                }

                // 主题色彩: header carries the reset icon (upstream
                // _PrimaryColorItem), shown only when non-default.
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("主题色彩")
                            .font(.headline)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        Spacer()
                        if isNonDefaultColor {
                            Button { showResetConfirm = true } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                            }
                            .buttonStyle(UpstreamTintButtonStyle())
                            .accessibilityLabel("恢复默认颜色")
                        }
                    }
                    VStack(spacing: 0) {
                        // v0.2.141 (C2-d1): ONE swatch row, as upstream's
                        // _ColorSwatches Wrap — the old split grids (main
                        // presets / extra presets / custom list) are merged.
                        // The presets are upstream's 8 + the teal preset
                        // this app already shipped (kept) + magenta (the
                        // MuYu video's primary); custom colours follow in
                        // the same row. The add control stays below the row
                        // (upstream's _AddColorButton opens a colour sheet;
                        // ours keeps the inline picker).
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                            ForEach(ThemeAccent.allCases) { accent in
                                Button {
                                    themeStore.accent = accent
                                    themeStore.customAccentHex = nil
                                    themeStore.save()
                                } label: {
                                    VStack(spacing: 6) {
                                        swatchCircle(
                                            color: accent.color,
                                            isSelected: themeStore.customAccentHex == nil && themeStore.accent == accent
                                        )
                                        Text(accent.label)
                                            .font(.caption2)
                                            .foregroundStyle(themeStore.customAccentHex == nil && themeStore.accent == accent ? Color(.label) : .secondary)
                                    }
                                }
                                .buttonStyle(UpstreamInkButtonStyle())
                            }
                            ForEach(Self.extraPresets, id: \.hex) { preset in
                                Button {
                                    themeStore.customAccentHex = preset.hex
                                    themeStore.save()
                                } label: {
                                    VStack(spacing: 6) {
                                        swatchCircle(
                                            color: Color(hex: preset.hex) ?? .gray,
                                            isSelected: themeStore.customAccentHex == preset.hex
                                        )
                                        Text(preset.label)
                                            .font(.caption2)
                                            .foregroundStyle(themeStore.customAccentHex == preset.hex ? Color(.label) : .secondary)
                                    }
                                }
                                .buttonStyle(UpstreamInkButtonStyle())
                            }
                            ForEach(themeStore.customColors, id: \.self) { hex in
                                Button {
                                    themeStore.customAccentHex = hex
                                    themeStore.save()
                                } label: {
                                    VStack(spacing: 6) {
                                        swatchCircle(
                                            color: Color(hex: hex) ?? .gray,
                                            isSelected: themeStore.customAccentHex == hex
                                        )
                                        Text(hex)
                                            .font(.system(size: 9))
                                            .foregroundStyle(themeStore.customAccentHex == hex ? Color(.label) : .secondary)
                                    }
                                }
                                .buttonStyle(UpstreamInkButtonStyle())
                                // Upstream's swatch menu (theme.dart
                                // _ColorSwatches) has 编辑 + 删除 with a
                                // confirm dialog; ours keeps the delete
                                // half of that menu (no edit flow exists
                                // here), now with upstream's confirm.
                                .contextMenu {
                                    Button("删除", role: .destructive) {
                                        deletingCustomColor = hex
                                    }
                                }
                            }
                        }
                        .padding(16)
                        // v0.2.192 (TH3): upstream theme.dart:279-290
                        // — 配色风格 is an options row INSIDE the
                        // 主题色彩 card, not its own card.
                        UpstreamDivider(leading: 16)
                        Picker("配色风格", selection: $themeStore.colorStyle) {
                            ForEach(ThemeColorStyle.allCases) { style in
                                Text(style.label).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: themeStore.colorStyle) { _, _ in themeStore.save() }
                        .padding(16)
                        // v0.2.192 (TH6): upstream theme.dart:375,
                        // 1068-1135 — adding a colour opens the
                        // custom-colour page (Scaffold + confirm ✓
                        // bare icon), not an inline picker.
                        UpstreamDivider(leading: 16)
                        NavigationLink {
                            CustomColorPage(initialColor: .blue) { hex in
                                guard !themeStore.customColors.contains(hex) else { return false }
                                themeStore.customColors.append(hex)
                                themeStore.customAccentHex = hex
                                themeStore.save()
                                return true
                            }
                        } label: {
                            HStack(spacing: 16) {
                                UpstreamRowIcon(systemName: "plus.circle")
                                Text("添加颜色")
                                    .font(.body)
                                    .foregroundStyle(Color(.label))
                                Spacer()
                                UpstreamChevron()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowOpenMorphButtonStyle())
                    }
                    .background(
                        ConcordTheme.cardBackground,
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    Text("主题色会用在按钮、开关、选中状态和进度条上。生动：原样；柔和：降低饱和度；单色：灰色主题色。")
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }

                footerSection(header: "底栏", footer: "悬浮：底部悬浮胶囊栏；停靠：系统自带底部标签栏。") {
                    Picker("底栏", selection: $themeStore.navBarStyle) {
                        ForEach(ThemeNavBarStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: themeStore.navBarStyle) { _, _ in themeStore.save() }
                    .padding(16)
                }

                footerSection(header: "选项卡动画", footer: "滑动：页面左右滑动切换；淡入：页面淡入淡出切换。") {
                    Picker("选项卡动画", selection: $themeStore.tabAnimation) {
                        ForEach(ThemeTabAnimation.allCases) { animation in
                            Text(animation.label).tag(animation)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: themeStore.tabAnimation) { _, _ in themeStore.save() }
                    .padding(16)
                }

                footerSection(header: "液态玻璃", footer: "液态玻璃需要 iOS 26 及支持玻璃材质的界面；当前版本只保存你的选择，界面暂无可见变化。") {
                    Picker("液态玻璃", selection: $themeStore.liquidGlass) {
                        ForEach(ThemeLiquidGlassMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: themeStore.liquidGlass) { _, _ in themeStore.save() }
                    .padding(16)
                }

                footerSection(header: "字体", footer: "系统默认字体，或已安装的任意字体。") {
                    NavigationLink {
                        FontPickerView().modifier(FullScreenDragBack())
                    } label: {
                        UpstreamNavRowContent(
                            icon: "textformat",
                            title: "字体",
                            value: fontStore.selectedFamily ?? "默认"
                        )
                    }
                    // v0.2.219 (P4): upstream theme.dart:784-860
                    // _FontFamilyItem is PressSurface (Ink). Same
                    // pattern as the "添加颜色" NavigationLink in this
                    // file (:222) and the MITM rows in
                    // AdvancedConfigView — this is a ScrollView card,
                    // not a List row, so there is no system highlight
                    // for the Ink to stack with.
                    .buttonStyle(RowOpenMorphButtonStyle())
                }

                footerSection(header: "文本缩放", footer: nil) {
                    // v0.2.192 (TH8): upstream theme.dart:863-960
                    // _TextScaleFactorItem — a 跟随系统/自定义
                    // segmented control, an Aa preview scaled by
                    // the effective scale, a slider and a percent
                    // pill. Range stays 0.8–1.4 (constant.dart
                    // :50-51). In 跟随系统 mode the preview shows
                    // the system scale (1.0 here — the root applies
                    // no override) and the slider is disabled.
                    // v0.2.218 (P2-3): the segmented control is
                    // self-drawn (textScaleSegmented) — upstream
                    // SegmentedControl slides its pill; the native
                    // .segmented picker animates neither the pill
                    // nor the labels.
                    textScaleSegmented
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    UpstreamDivider(leading: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Aa")
                            .font(.system(size: 28 * effectiveTextScale, weight: .bold))
                            .foregroundStyle(Color(.label))
                        Text("预览 AaBbCc 1234")
                            .font(.system(size: 17 * effectiveTextScale))
                            .foregroundStyle(Color(.label))
                    }
                    // v0.2.218 (P2-3): upstream's preview resizes
                    // over 200 ms (AnimatedSize) when the scale
                    // changes — the slider drag and the mode switch
                    // both retarget this animation.
                    .animation(.easeOut(duration: 0.2), value: effectiveTextScale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    UpstreamDivider(leading: 16)
                    HStack(spacing: 12) {
                        Text("A")
                            .font(.footnote)
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        Slider(value: $themeStore.textScale, in: 0.8...1.4, step: 0.05)
                            .onChange(of: themeStore.textScale) { _, _ in themeStore.save() }
                            .disabled(!themeStore.textScaleEnabled)
                        Text("\(Int(effectiveTextScale * 100))%")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(ConcordTheme.tonalFill, in: Capsule())
                            .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 56)
                    if themeStore.textScaleEnabled && themeStore.textScale != 1.0 {
                        UpstreamDivider(leading: 16)
                        HStack {
                            Spacer()
                            Button("恢复") {
                                themeStore.textScale = 1.0
                                themeStore.save()
                            }
                            .font(.footnote)
                            // v0.2.219 (E): upstream's text-scale
                            // reset is ElasticPress (theme.dart
                            // _ResetButton: TonalButtonTheme +
                            // ElasticPress around an IconButton) —
                            // swell, not the SwiftUI default dim.
                            // The form is ours-only text, the
                            // primitive is upstream's.
                            .buttonStyle(UpstreamSwellButtonStyle())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            // v0.2.66: tab-bar clearance for pushed pages.
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "主题")
        // FlClash theme.dart:109-135 _PrimaryColorItem reset:
        // confirm, then back to the default blue + vivid
        // style (and the preset list back to the defaults,
        // which here means clearing user-added swatches).
        .alert("恢复默认颜色吗？", isPresented: $showResetConfirm) {
            Button("恢复默认", role: .destructive) {
                themeStore.accent = .blue
                themeStore.customAccentHex = nil
                themeStore.customColors = []
                themeStore.colorStyle = .vivid
                themeStore.save()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("主题色会回到默认蓝色，颜色风格回到生动，自己添加的颜色也会清空。")
        }
        // Upstream _handleDelete confirms before removing a
        // custom colour (and falls back to the default blue when
        // the deleted colour was the active one).
        .alert("删除这个自定义颜色吗？", isPresented: Binding(
            get: { deletingCustomColor != nil },
            set: { if !$0 { deletingCustomColor = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let hex = deletingCustomColor {
                    themeStore.customColors.removeAll { $0 == hex }
                    if themeStore.customAccentHex == hex {
                        themeStore.customAccentHex = nil
                    }
                    themeStore.save()
                }
                deletingCustomColor = nil
            }
            Button("取消", role: .cancel) { deletingCustomColor = nil }
        }
    }

    /// One card section with a 13pt grey footer line under it.
    private func footerSection<Content: View>(
        header: String?,
        footer: String?,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            UpstreamCardSection(header: header) {
                content()
            }
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(ConcordTheme.onSurfaceVariant)
                    .padding(.horizontal, 16)
            }
        }
    }

    /// The 44pt colour circle with the v0.2.216 P1-12 selection
    /// treatment: an accent ring just outside the circle that
    /// fades in over 200 ms, and a checkmark that pops in from
    /// scale 0 (spring) — black on light swatches, white on dark
    /// ones. The ring is an overlay, so it never changes the
    /// cell's 44pt layout.
    private func swatchCircle(color: Color, isSelected: Bool) -> some View {
        ZStack {
            Circle()
                .fill(color)
                .frame(width: 44, height: 44)
                .overlay {
                    Circle()
                        .strokeBorder(ConcordTheme.accent, lineWidth: 2)
                        .frame(width: 52, height: 52)
                        .opacity(isSelected ? 1 : 0)
                        .animation(.easeInOut(duration: 0.2), value: isSelected)
                }
            Image(systemName: "checkmark")
                .font(.callout.weight(.semibold))
                .fontWeight(.bold)
                .foregroundStyle(Self.isLight(color) ? Color.black : Color.white)
                .scaleEffect(isSelected ? 1 : 0)
                .opacity(isSelected ? 1 : 0)
                .animation(.spring(response: 0.3, dampingFraction: 0.65), value: isSelected)
        }
    }

    /// Relative-luminance lightness test (Rec. 601 luma): a swatch
    /// reads as light when its luma is above 0.5, so the checkmark
    /// on it is black; dark swatches get a white checkmark.
    private static func isLight(_ color: Color) -> Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        return 0.299 * red + 0.587 * green + 0.114 * blue > 0.5
    }

    /// One appearance choice row: grey leading icon, 17pt title,
    /// accent checkmark when selected.
    private func appearanceRow(_ appearance: ThemeAppearance) -> some View {
        Button {
            themeStore.appearance = appearance
            themeStore.save()
        } label: {
            HStack(spacing: 16) {
                UpstreamRowIcon(systemName: appearance.icon)
                Text(appearance.label)
                    .font(.body)
                    .foregroundStyle(Color(.label))
                Spacer()
                if themeStore.appearance == appearance {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ConcordTheme.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(UpstreamInkButtonStyle())
    }

    /// The scale the Aa preview renders at: the custom scale
    /// when enabled, otherwise the system scale (the root applies
    /// no override, so 1.0 here — upstream reads the live system
    /// scale via systemTextScaleOf, which has no SwiftUI
    /// equivalent on this page).
    private var effectiveTextScale: Double {
        themeStore.textScaleEnabled ? themeStore.textScale : 1.0
    }

    /// The text-scale mode control, self-drawn (v0.2.218 P2-3):
    /// upstream SegmentedControl is a track with a pill that
    /// slides between the segments (AnimatedAlign, 250 ms
    /// easeOutCubic) while the labels change colour and weight
    /// in 200 ms — the native .segmented picker animates
    /// neither. The pill slides on its x offset (the track is
    /// the tertiary fill; the pill is white in light mode and
    /// system grey 4 in dark mode, like the native control's
    /// selected segment). Unselected segments keep Ink; the
    /// selected segment has none (tapping it changes nothing).
    private var textScaleSegmented: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(colorScheme == .dark ? Color(.systemGray4) : .white)
                    .shadow(color: .black.opacity(0.12), radius: 2, x: 0, y: 1)
                    .frame(width: (geo.size.width - 4) / 2, height: 28)
                    .offset(x: themeStore.textScaleEnabled ? geo.size.width / 2 + 2 : 2)
                    // easeOutCubic, 250 ms — the same curve the
                    // app uses for pill slides (ProxiesView).
                    .animation(.timingCurve(0.215, 0.61, 0.355, 1.0, duration: 0.25), value: themeStore.textScaleEnabled)
                HStack(spacing: 0) {
                    textScaleSegment(title: "跟随系统", value: false)
                    textScaleSegment(title: "自定义", value: true)
                }
            }
        }
        .frame(height: 32)
    }

    /// One segment of the text-scale control: the label changes
    /// colour and weight in 200 ms; an unselected segment is a
    /// Button with Ink, the selected one a plain Button (no
    /// feedback — tapping it is a no-op).
    @ViewBuilder
    private func textScaleSegment(title: String, value: Bool) -> some View {
        let selected = themeStore.textScaleEnabled == value
        let label = Text(title)
            .font(.subheadline)
            .fontWeight(selected ? .semibold : .regular)
            .foregroundStyle(selected ? Color(.label) : .secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.2), value: themeStore.textScaleEnabled)
        if selected {
            Button {
                guard themeStore.textScaleEnabled != value else { return }
                themeStore.textScaleEnabled = value
                themeStore.save()
            } label: { label }
                .buttonStyle(.plain)
        } else {
            Button {
                guard themeStore.textScaleEnabled != value else { return }
                themeStore.textScaleEnabled = value
                themeStore.save()
            } label: { label }
                .buttonStyle(UpstreamInkButtonStyle(cornerRadius: 7))
        }
    }

    /// "#RRGGBB" for a picked colour.
    static func hexString(of color: Color) -> String? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return nil
        }
        return String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
}

// MARK: - Custom colour page (v0.2.192 TH6)

/// Upstream _CustomColorSheet (theme.dart:1068-1135): a pushed
/// page titled 自定义颜色 with a confirm ✓ bare icon in the top
/// bar; confirming adds the colour (via onConfirm, which returns
/// false when the colour already exists) and pops. The colour
/// itself is picked with the system ColorPicker — upstream's
/// Palette has no SwiftUI equivalent on this page — plus a live
/// swatch + hex preview.
private struct CustomColorPage: View {
    let initialColor: Color
    /// Adds the hex; returns false when it already exists.
    let onConfirm: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var selectedColor: Color
    @State private var message: String?

    init(initialColor: Color, onConfirm: @escaping (String) -> Bool) {
        self.initialColor = initialColor
        self.onConfirm = onConfirm
        _selectedColor = State(initialValue: initialColor)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                UpstreamCardSection(header: "预览") {
                    HStack(spacing: 16) {
                        Circle()
                            .fill(selectedColor)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("AaBbCc 1234")
                                .font(.system(size: 20))
                                .foregroundStyle(Color(.label))
                            Text(ThemePickerView.hexString(of: selectedColor) ?? "")
                                .font(.footnote.monospaced())
                                .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        }
                        Spacer()
                    }
                    .padding(16)
                }
                UpstreamCardSection(header: "颜色") {
                    ColorPicker("自定义颜色", selection: $selectedColor)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                }
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(ConcordTheme.onSurfaceVariant)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            .padding(.bottom, ConcordTheme.pushedPageClearance)
        }
        .background(ConcordTheme.pageBackground)
        .upstreamNavBar(title: "自定义颜色")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                UpstreamBarButton(systemName: "checkmark", label: "common.confirm".l10n) {
                    guard let hex = ThemePickerView.hexString(of: selectedColor) else { return }
                    if onConfirm(hex) {
                        dismiss()
                    } else {
                        message = "这个颜色已经加过了"
                    }
                }
            }
        }
    }
}
