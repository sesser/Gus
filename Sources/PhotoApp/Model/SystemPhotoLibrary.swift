import Foundation
import os
import Photos
import PhotoCore

/// The person's System Photo Library through PhotoKit (issue #299): the only
/// file in the repository that imports Photos (R14, AC13), constructed only by
/// the library app's normal launch (`PublishModel.photoLibraryForLaunch`).
///
/// It asks for add-only access and nothing else (R4): there is no fetch, no
/// album, no content edit, no read of any kind here. Every call checks the
/// launch rule again and, for a scripted or test launch, fails closed without
/// a PhotoKit call, so nothing can prompt there.
struct SystemPhotoLibrary: PhotoLibraryDestination {
    private static var mayCall: Bool {
        PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: Bundle.main.bundleIdentifier, options: .current)
    }

    func accessStatus() -> PhotoLibraryAccess {
        guard Self.mayCall else { return .restricted }
        return Self.access(PHPhotoLibrary.authorizationStatus(for: .addOnly))
    }

    func requestAccess() async -> PhotoLibraryAccess {
        guard Self.mayCall else { return .restricted }
        return Self.access(await PHPhotoLibrary.requestAuthorization(for: .addOnly))
    }

    func add(_ request: PhotoLibraryAddRequest) async throws(PhotoLibraryFailure) -> String? {
        guard Self.mayCall else { throw .accessRestricted }
        // The change block is @Sendable: the identifier leaves it through a lock.
        let identifier = OSAllocatedUnfairLock<String?>(initialState: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let creation = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = request.fileName
                // Copied into the library; the temporary file is removed after (R13).
                creation.addResource(with: .photo, fileURL: request.file, options: options)
                if let date = request.creationDate { creation.creationDate = date }
                let placeholder = creation.placeholderForCreatedAsset?.localIdentifier
                identifier.withLock { $0 = placeholder }
            }
        } catch {
            let error = error as NSError
            throw PhotoLibraryFailure(domain: error.domain, code: error.code, reason: error.localizedDescription)
        }
        // The change committed: the photo is in Photos even if no identifier
        // came back (nil), and the job records it as added (code review C2).
        return identifier.withLock { $0 }
    }

    /// A limited grant counts as authorized; a status this build does not
    /// know reads as denied (design §13.1).
    private static func access(_ status: PHAuthorizationStatus) -> PhotoLibraryAccess {
        switch status {
        case .notDetermined: .notDetermined
        case .authorized, .limited: .authorized
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }
}
