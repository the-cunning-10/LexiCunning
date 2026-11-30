import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum VocabFileTransfer {
    static let baseFileName = "LexiCunning"
    static let fileExtension = "json"
    static var fullFileName: String { "\(baseFileName).\(fileExtension)" }

    static var localLexiCunningURL: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return docs.appendingPathComponent(fullFileName)
    }

    @discardableResult
    static func writeLexiCunningFile(entries: [VocabEntry]) -> URL? {
        let jsonString = VocabStorage.exportJSON(entries)
        guard let data = jsonString.data(using: .utf8) else { return nil }

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fullFileName)
        try? FileManager.default.removeItem(at: tempURL)
        try? data.write(to: tempURL, options: .atomic)

        if let localURL = localLexiCunningURL {
            try? FileManager.default.removeItem(at: localURL)
            try? data.write(to: localURL, options: .atomic)
        }

        return tempURL
    }

    static func presentShareSheet(for fileURL: URL) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
                  let rootVC = findTopViewController(from: scene.windows.first(where: \.isKeyWindow)?.rootViewController) else {
                return
            }

            let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = rootVC.view
                popover.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 1, height: 1)
            }
            rootVC.present(activityVC, animated: true)
        }
    }

    static func importFromFileURL(_ url: URL, into currentEntries: [VocabEntry]) -> Result<(entries: [VocabEntry], addedCount: Int), Error> {
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            return VocabStorage.importJSON(content, into: currentEntries).map { (merged, added) in
                (entries: merged, addedCount: added)
            }
        } catch {
            return .failure(error)
        }
    }

    private static func findTopViewController(from base: UIViewController?) -> UIViewController? {
        if let nav = base as? UINavigationController {
            return findTopViewController(from: nav.visibleViewController)
        }
        if let tab = base as? UITabBarController, let selected = tab.selectedViewController {
            return findTopViewController(from: selected)
        }
        if let presented = base?.presentedViewController {
            return findTopViewController(from: presented)
        }
        return base
    }
}