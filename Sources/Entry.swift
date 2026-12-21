import Foundation
import SwiftUI
import GnoixPluginKit

/// 番茄小说 Gnoix 插件。界面形态参考 POf-L/Fanqie-novel-Downloader
/// （该仓库无许可证且源码未公开），全部重写，未使用其代码与图标。
@objc(FanqiePluginEntry)
@MainActor
public final class FanqiePluginEntry: NSObject, GnoixPluginEntryPoint {
    public static func register() {
        ModuleRegistry.shared.register(
            RegisteredModule(
                descriptor: FanqieModule.descriptor,
                capabilities: FanqieModule.capabilities,
                makeModule: { FanqieModule() }
            )
        )
    }
}

@MainActor
public final class FanqieModule: GnoixModule {
    public static var descriptor = GnoixModuleDescriptor(
        id: "fanqie",
        title: "番茄小说",
        iconSystemName: "book.fill",
        order: 140,
        version: "1.1.0"
    )
    public static var capabilities: Set<GnoixCapability> = [.largeCache]

    public init() {}

    public func makeRootView(context: GnoixModuleContext) -> AnyView {
        FanqieStorage.injectedDirectory = context.storage.dataDirectory
        return AnyView(RootView())
    }

    public func makeSettingsView(context: GnoixModuleContext) -> AnyView? {
        FanqieStorage.injectedDirectory = context.storage.dataDirectory
        return AnyView(SettingsView())
    }

    public func moduleWillUnload() {}
}
