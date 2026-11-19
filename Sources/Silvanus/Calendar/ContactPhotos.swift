@preconcurrency import Contacts
import Foundation

/// Attendee photos from the Mac's Contacts, for the circles on Coming up. The live one reads
/// Contacts, read-only, only after Connect Calendar or Connect Contacts asked; it matches
/// people by email address, never by name, so a photo is never someone else's. Snapshots
/// and the self-test use made-up photos and never ask. Nothing goes over the network.
struct ContactPhotos {
    /// Reuses the calendar's three answers: not asked, allowed, turned down.
    var access: () -> CalendarAccess
    /// Asks macOS for access (once; later calls return the answer already given).
    var request: () async -> CalendarAccess
    /// The thumbnail for each address that has one, keyed by the lowercased address.
    /// Addresses without a contact, or a contact without a photo, are left out.
    var photos: @Sendable (_ addresses: Set<String>) async -> [String: Data]
    /// Calls back when Contacts change. The self-test's never does.
    var onChange: (@escaping @MainActor () -> Void) -> Void

    static let live: ContactPhotos = {
        let store = CNContactStore()
        return ContactPhotos(
            access: { access(CNContactStore.authorizationStatus(for: .contacts)) },
            request: {
                _ = try? await store.requestAccess(for: .contacts)
                return access(CNContactStore.authorizationStatus(for: .contacts))
            },
            photos: { addresses in
                guard readable(CNContactStore.authorizationStatus(for: .contacts)) else { return [:] }
                // Off the main actor: each lookup reads the Contacts database.
                return await Task.detached(priority: .utility) {
                    var found: [String: Data] = [:]
                    let keys = [CNContactThumbnailImageDataKey, CNContactImageDataAvailableKey] as [CNKeyDescriptor]
                    for address in addresses {
                        let predicate = CNContact.predicateForContacts(matchingEmailAddress: address)
                        let matches = (try? store.unifiedContacts(matching: predicate, keysToFetch: keys)) ?? []
                        if let data = matches.first(where: { $0.imageDataAvailable && $0.thumbnailImageData != nil })?.thumbnailImageData {
                            found[address.lowercased()] = data
                        }
                    }
                    return found
                }.value
            },
            onChange: { changed in
                NotificationCenter.default.addObserver(forName: .CNContactStoreDidChange, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { changed() }
                }
            })
    }()

    /// No Contacts at all: test runs, until they set their own photos.
    static func fixed(_ photos: [String: Data] = [:], access: CalendarAccess = .allowed) -> ContactPhotos {
        let allowed = access == .allowed
        return ContactPhotos(access: { access }, request: { access },
                             photos: { addresses in
                                 allowed ? photos.filter { addresses.contains($0.key) } : [:]
                             },
                             onChange: { _ in })
    }

    private static func access(_ status: CNAuthorizationStatus) -> CalendarAccess {
        readable(status) ? .allowed : status == .notDetermined ? .notAsked : .denied
    }

    /// Allowed. (macOS has no limited Contacts access.)
    private nonisolated static func readable(_ status: CNAuthorizationStatus) -> Bool {
        status == .authorized
    }
}
