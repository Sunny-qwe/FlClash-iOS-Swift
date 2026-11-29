// BrandIcons.swift — bundled brand icons (MuYu lib/common/brand_icons.dart).
//
// v0.2.141 icons revert (user 2026-11-27 ~00:12, "三处都改回上游的样子"):
// group icons no longer come only from the user's own packs. The
// built-in marks are MuYu's 20-entry map over Simple Icons 13.0.0
// (CC0) SVGs, rendered here from the embedded PNGs in
// BrandIconData.swift (black glyph on transparent, so
// .renderingMode(.template) reproduces MuYu's SvgTheme(currentColor:)
// tinting). Upstream FlClash rs.1 itself has NO built-in brand
// icons — icon sets there are 100% user-imported — but the MuYu
// build the user compares against has this map, and the revert
// restores it.
//
// Resolution order (MuYu lib/widgets/icon.dart GroupBrandIcon,
// with the user's pack inserted before the bundled tier, per the
// user's §7 icon-source direction): the profile's own icon URL
// wins, then the user-imported icon pack (IconPackStore), then the
// bundled brand below, then the monogram. The pack wins when both
// match, so a user's own pack is never shadowed by a bundled mark.
//
// Matching is MuYu's: compact the name (lowercase, strip
// non-alphanumerics) and look it up exactly — "YouTube" and
// "youtube!" both match 'youtube'; "YouTube Premium" does not
// (the compacted key 'youtubepremium' is not in the map).

import SwiftUI
import UIKit

/// One bundled brand mark: an embedded PNG or an SF Symbol glyph.
enum BrandIcon {
    /// Key into BrandIconData.all (a black-on-transparent PNG).
    case image(String)
    /// An SF Symbol name (MuYu's glyph entries, e.g. rocket → send).
    case glyph(String)
}

enum BrandIcons {
    /// MuYu's _brandIcons map, verbatim (20 keys; chatgpt/disney/
    /// prime are aliases of the openai/disneyplus/primevideo art,
    /// rocket is a glyph, not an image) — plus the v0.2.181
    /// extension (38 keys): 26 Simple Icons marks (current
    /// release, CC0 — the 13.0.0 set no longer carries them, or
    /// they postdate it) and 10 Wikimedia Commons logos
    /// converted to black silhouettes (microsoft/copilot/grok/
    /// midjourney/douyin/amap/didi/iqiyi/toutiao/youku). Keys are
    /// the compacted GROUP names ("通义千问", "微信", "微博", …),
    /// so a group matches its own brand instead of sharing one
    /// emoji with its whole category.
    private static let brandIcons: [String: BrandIcon] = [
        "apple": .image("brand-apple"),
        "appletv": .image("brand-appletv"),
        "bilibili": .image("brand-bilibili"),
        // v0.2.181: the group is named 哔哩哔哩, not "bilibili" —
        // the Latin key never matched it (its compacted key is
        // 哔哩哔哩), so it fell back to the 📹 emoji all along.
        "哔哩哔哩": .image("brand-bilibili"),
        "chatgpt": .image("brand-openai"),
        "claude": .image("brand-claude"),
        "discord": .image("brand-discord"),
        "disney": .image("brand-disneyplus"),
        "disneyplus": .image("brand-disneyplus"),
        "gemini": .image("brand-gemini"),
        "github": .image("brand-github"),
        "google": .image("brand-google"),
        "netflix": .image("brand-netflix"),
        "openai": .image("brand-openai"),
        "prime": .image("brand-primevideo"),
        "primevideo": .image("brand-primevideo"),
        "spotify": .image("brand-spotify"),
        "steam": .image("brand-steam"),
        "tiktok": .image("brand-tiktok"),
        "youtube": .image("brand-youtube"),
        // MuYu: rocket → AppGlyphs.send (a paper-plane glyph).
        "rocket": .glyph("paperplane.fill"),
        // v0.2.181 — Simple Icons (current release, CC0).
        "anthropic": .image("brand-anthropic"),
        "perplexity": .image("brand-perplexity"),
        "deepseek": .image("brand-deepseek"),
        "kimi": .image("brand-kimi"),
        "通义千问": .image("brand-qwen"),
        "qwen": .image("brand-qwen"),
        "微信": .image("brand-wechat"),
        "支付宝": .image("brand-alipay"),
        "淘宝天猫": .image("brand-taobao"),
        "快手": .image("brand-kuaishou"),
        "小红书": .image("brand-xiaohongshu"),
        "微博": .image("brand-sinaweibo"),
        "weibo": .image("brand-sinaweibo"),
        "百度": .image("brand-baidu"),
        "网易云音乐": .image("brand-neteasecloudmusic"),
        "知乎": .image("brand-zhihu"),
        "美团": .image("brand-meituan"),
        "携程": .image("brand-tripdotcom"),
        "豆瓣": .image("brand-douban"),
        "telegram": .image("brand-telegram"),
        "twitter": .image("brand-x"),
        "instagram": .image("brand-instagram"),
        "facebook": .image("brand-facebook"),
        "whatsapp": .image("brand-whatsapp"),
        "reddit": .image("brand-reddit"),
        "pinterest": .image("brand-pinterest"),
        "line": .image("brand-line"),
        "linkedin": .image("brand-linkedin"),
        // v0.2.181 — Wikimedia Commons (official logos,
        // converted to black silhouettes; see the generator
        // script header for the per-logo notes).
        "copilot": .image("brand-copilot-icon"),
        "grok": .image("brand-grok"),
        "midjourney": .image("brand-midjourney"),
        "抖音": .image("brand-douyin"),
        "高德地图": .image("brand-amap"),
        "滴滴": .image("brand-didi"),
        "爱奇艺": .image("brand-iqiyi"),
        "今日头条": .image("brand-toutiao"),
        "优酷": .image("brand-youku"),
        "microsoft": .image("brand-microsoft"),
    ]

    /// MuYu's _compactBrandName: lowercase, strip non-alphanumerics.
    /// OneDrive is absent: Simple Icons 13.0.0 carries neither it
    /// nor Microsoft (MuYu's comment, kept) — Microsoft is covered
    /// since v0.2.181 via the Wikimedia Commons 4-squares mark.
    static func compactName(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The built-in mark for a group name, or nil when no brand
    /// matches (MuYu brandIconFor, exact compacted-key lookup only).
    static func icon(for name: String) -> BrandIcon? {
        let key = compactName(name)
        guard !key.isEmpty else { return nil }
        return brandIcons[key]
    }

    /// Whether any bundled brand matches this name (for the
    /// member/selected-icon helpers, which return nil when a group
    /// has no icon anywhere — a brand match turns into the name
    /// string so GroupIconImageView resolves it there).
    static func hasBrand(for name: String) -> Bool {
        icon(for: name) != nil
    }

    /// Decoded brand marks, cached once (v0.2.175 S5): view(for:)
    /// used to base64-decode + rebuild the UIImage on every
    /// evaluation, so every Proxies row re-decoded on each scroll
    /// frame. 52 marks at 144×144 — negligible memory. NSCache is
    /// thread-safe, so no locking is needed; a failed decode is
    /// not cached, so a later retry can succeed.
    private static let imageCache = NSCache<NSString, UIImage>()

    private static func cachedImage(for resource: String) -> UIImage? {
        if let hit = imageCache.object(forKey: resource as NSString) { return hit }
        guard let data = BrandIconData.all[resource].flatMap({ Data(base64Encoded: $0) }),
              let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: resource as NSString)
        return image
    }

    /// The mark as a tintable SwiftUI view (template rendering, so
    /// the caller supplies the colour via .foregroundStyle, as
    /// MuYu's SvgTheme(currentColor:) does).
    @ViewBuilder
    static func view(for brand: BrandIcon) -> some View {
        switch brand {
        case .image(let resource):
            if let uiImage = cachedImage(for: resource) {
                Image(uiImage: uiImage)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
            }
        case .glyph(let systemName):
            Image(systemName: systemName)
                .resizable()
                .scaledToFit()
        }
    }
}
