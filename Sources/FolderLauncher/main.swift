import AppKit

// Each folder bundle's Info.plist carries its folder ID. Hand it to PocketDock and exit.
let folderID = Bundle.main.object(forInfoDictionaryKey: "PDFolderID") as? String ?? ""
if let url = URL(string: "pocketdock://open/\(folderID)") {
    NSWorkspace.shared.open(url)
}
