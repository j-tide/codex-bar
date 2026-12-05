import Foundation

struct AppUpdateRelease: Equatable {
    let tagName: String
    let title: String
    let assetName: String
    let assetURL: URL
    let assetSize: Int64
    let assetDigest: String?

    var displayName: String {
        title.isEmpty ? tagName : title
    }
}

enum AppUpdateError: Error {
    case invalidReleaseResponse
    case badServerStatus(Int)
    case noInstallableAsset
    case downloadMissingFile
    case digestMismatch
    case appNotFoundInArchive
    case bundleIdentifierMismatch
    case stagedVersionMismatch
    case adHocDowngrade
    case translocatedApp
    case installLocationNotWritable(String)
    case toolFailed(String)
    case installerLaunchFailed(String)
}
