import Foundation
import SwiftUI
import UnswapSystem

extension CacheGuideCatalog {
    /// Caches added after the first catalog: partial download sweeps and tool caches with an owner guard.
    static func registerAddedCaches(into map: inout [String: CacheGuide]) {
        registerPartialDownloads(into: &map)
        registerOwnedCaches(into: &map)
    }

    private static func registerOwnedCaches(into map: inout [String: CacheGuide]) {
        map["npm-cache"] = CacheGuide(
            title: "npm package cache",
            summary: "Downloaded package tarballs and metadata that npm keeps in ~/.npm/_cacache.",
            whatStaysSafe: "Project node_modules, package-lock.json, ~/.npmrc, and npx environments stay untouched.",
            afterDeleting: "npm downloads packages again on the next install. Blocked while npm or npx runs.",
            symbolName: "shippingbox"
        )
        map["yarn-classic"] = CacheGuide(
            title: "Yarn package cache",
            summary: "Package cache of Yarn 1 (classic). Yarn 2+ keeps its cache elsewhere and stays untouched.",
            whatStaysSafe: "Project node_modules, yarn.lock, and Yarn 2+ caches stay untouched.",
            afterDeleting: "Yarn downloads packages again on the next install. Blocked while Yarn runs.",
            symbolName: "shippingbox"
        )
        map["homebrew"] = CacheGuide(
            title: "Homebrew download cache",
            summary: "Bottles and source archives Homebrew downloaded for installs and upgrades.",
            whatStaysSafe: "Installed formulae, casks, and your Homebrew prefix stay untouched.",
            afterDeleting: "Homebrew downloads a file again only if it needs it. Blocked while brew runs.",
            symbolName: "mug"
        )
        map["xcode-derived-data"] = CacheGuide(
            title: "Xcode DerivedData",
            summary: "Build products, indexes, and logs Xcode creates for each project.",
            whatStaysSafe: "Projects, source code, Archives, signing certificates, and simulators stay untouched.",
            afterDeleting: "The next build and indexing take longer once. Blocked while Xcode or xcodebuild runs.",
            symbolName: "hammer"
        )
        let deviceSupport = CacheGuide(
            title: "iOS device support files",
            summary: "Symbol files Xcode copies from each iPhone or iPad you connect, one folder per OS version.",
            whatStaysSafe: "Projects, Archives, and the devices themselves stay untouched.",
            afterDeleting: "Recopied when a device on that OS version connects. Old versions' crash logs lose symbols.",
            symbolName: "iphone"
        )
        map["xcode-ios-device-support"] = deviceSupport
        map["xcode-watchos-device-support"] = CacheGuide(
            title: "watchOS device support files",
            summary: "Symbol files Xcode copies from each Apple Watch you connect, one folder per OS version.",
            whatStaysSafe: deviceSupport.whatStaysSafe,
            afterDeleting: deviceSupport.afterDeleting,
            symbolName: "applewatch"
        )
    }
}
