import Foundation
import SwiftUI
import GnoixPluginKit

/// 番茄小说 Gnoix 插件。开发灵感来自 POf-L/Fanqie-novel-Downloader
/// （该仓库无许可证且源码未公开），全部重写，未使用其代码与图标。
/// 签名/解密/短剧取流走 lvguo-core（GPL-3.0，静态链接，
/// Vendor 随包提供源码与许可证，见 Core.swift）。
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
        version: "1.6.8"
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
