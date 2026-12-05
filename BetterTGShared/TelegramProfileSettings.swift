// TelegramProfileSettings.swift

import PhotosUI
import SwiftUI
import TDLibKit

// MARK: - EditProfileMode

enum EditProfileMode: String, Hashable, Identifiable {
    case all
    case photo
    case name
    case bio

    // MARK: Internal

    var id: Self { self }

    var navigationTitle: String {
        switch self {
        case .all:
            String(localized: .profileEditTitle)
        case .photo:
            String(localized: .profilePhotoTitle)
        case .name:
            String(localized: .profileChangeNameTitle)
        case .bio:
            String(localized: .profileEditBioTitle)
        }
    }
}

// MARK: - EditProfileView

struct EditProfileView: View {
    // MARK: Lifecycle

    init(
        service: any TelegramService,
        showsCancelButton: Bool = false,
        mode: EditProfileMode = .all,
    ) {
        self.service = service
        self.showsCancelButton = showsCancelButton
        self.mode = mode
    }

    // MARK: Internal

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(mode.navigationTitle)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        if showsCancelButton {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(.commonCancel, role: .cancel) { dismiss() }
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(.profileSave) { Task { await save() } }
                                .disabled(!canSave)
                        }
                    }
        }
        .task {
            guard !hasLoaded else { return }
            hasLoaded = true
            await loadProfile()
        }
        .onChange(of: pickedPhotoItem) { _, newValue in
            Task { await loadPickedPhoto(newValue) }
        }
        .alert(Text(.profileUpdateFailed), isPresented: errorIsPresented) {
            Button(.commonOK) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(
            Text(.profileUsernameTakenTitle),
            isPresented: Binding(
                get: { fragmentUsernameOffer != nil },
                set: { isPresented in
                    if !isPresented {
                        fragmentUsernameOffer = nil
                    }
                },
            ),
            presenting: fragmentUsernameOffer,
        ) { offeredUsername in
            Button(.profileViewOnFragment) {
                if let url = URL(string: "https://fragment.com/username/\(offeredUsername)") {
                    openURL(url)
                }
            }
            Button(.commonCancel, role: .cancel) {}
        } message: { _ in
            Text(.profileUsernameTakenMessage)
        }
    }

    // MARK: Private

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var bio = ""
    @State private var errorMessage: String?
    @State private var firstName = ""
    @State private var fragmentUsernameOffer: String?
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var lastName = ""
    @State private var loaded: LoadedProfile?
    @State private var pendingPhotoData: Data?
    @State private var photoData: Data?
    @State private var pickedPhotoItem: PhotosPickerItem?
    @State private var username = ""

    private let service: any TelegramService
    private let showsCancelButton: Bool
    private let mode: EditProfileMode

    private var canSave: Bool {
        guard !isSaving, !firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return isDirty
    }

    private var isDirty: Bool {
        guard let loaded else { return false }
        return firstName != loaded.firstName
            || lastName != loaded.lastName
            || bio != loaded.bio
            || username != loaded.username
            || pendingPhotoData != nil
    }

    private var errorIsPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    errorMessage = nil
                }
            },
        )
    }

    private var form: some View {
        Form {
            if mode == .all {
                Section {
                    photoSection
                    TextField(String(localized: .profileFirstName), text: $firstName)
                    TextField(String(localized: .profileLastName), text: $lastName)
                } footer: {
                    Text(.profileNameAndPhotoFooter)
                }
            } else if mode == .photo {
                Section {
                    photoSection
                } footer: {
                    Text(.profilePhotoFooter)
                }
            } else if mode == .name {
                Section {
                    TextField(String(localized: .profileFirstName), text: $firstName)
                    TextField(String(localized: .profileLastName), text: $lastName)
                } footer: {
                    Text(.profileNameFooter)
                }
            }

            if mode == .all || mode == .bio {
                Section {
                    TextField(String(localized: .profileBio), text: $bio, axis: .vertical)
                } header: {
                    Text(.profileBio)
                } footer: {
                    Text(.profileBioFooter)
                }
            }

            if mode == .all {
                Section {
                    Text("@")
                    TextField(String(localized: .profileUsername), text: $username)
                        .autocorrectionDisabled(true)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                } header: {
                    Text(.profileUsername)
                } footer: {
                    // Matches Telegram-iOS's Username.Help string verbatim (en.lproj/Localizable.strings).
                    Text(AttributedString(localized: .profileUsernameFooter))
                }
            }

            if isSaving {
                Section {
                    ProgressView(.profileSaving)
                }
            }
        }
    }

    private var photoSection: some View {
        let hasPhoto = photoData != nil || pendingPhotoData != nil
        return HStack {
            Spacer()
            VStack(spacing: 10) {
                ZStack {
                    if let previewData = pendingPhotoData ?? photoData,
                       let image = Image(profilePhotoData: previewData)
                    {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Circle()
                            .fill(.quaternary)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .accessibilityHidden(true)

                PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                    Text(hasPhoto ? .profileChangePhoto : .profileAddPhoto)
                }
            }
            Spacer()
        }
        .padding(.vertical, 8)
    }

    /// Mirrors Telegram-iOS's local `_internal_checkAddressNameFormat`. An empty string is
    /// allowed - it clears the username.
    private static func usernameFormatIssue(_ value: String) -> UsernameFormatIssue? {
        guard !value.isEmpty else { return nil }
        guard value.count >= 5 else { return .tooShort }
        guard let first = value.first else { return nil }
        if first == "_" {
            return .startsWithUnderscore
        }
        if first >= "0", first <= "9" {
            return .startsWithNumber
        }
        if value.hasSuffix("_") {
            return .endsWithUnderscore
        }
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_",
        )
        if value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return .invalidCharacters
        }
        return nil
    }

    /// Maps the raw Telegram/TDLib error strings that `setProfilePhoto`/`setName`/`setBio`/
    /// `setUsername` can throw to readable text. `USERNAME_PURCHASE_AVAILABLE` is handled at the
    /// call site instead, with its own Fragment alert.
    private static func editProfileErrorMessage(_ error: Swift.Error) -> String {
        guard let error = error as? TDLibKit.Error else {
            return telegramErrorDescription(error)
        }
        let message = error.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if error.code == 429 || message.hasPrefix("FLOOD_WAIT") || message.hasPrefix("Too Many Requests") {
            return String(localized: .profileErrorFlood)
        }
        switch message {
        case "USERNAME_INVALID":
            return String(localized: .profileErrorUsernameInvalid)
        case "USERNAME_OCCUPIED":
            return String(localized: .profileErrorUsernameOccupied)
        case "USERNAMES_ACTIVE_TOO_MUCH":
            return String(localized: .profileErrorTooManyUsernames)
        case "ABOUT_NOT_MODIFIED", "NAME_NOT_MODIFIED", "USERNAME_NOT_MODIFIED":
            return String(localized: .profileErrorNotModified)
        case "FIRSTNAME_INVALID":
            return String(localized: .profileErrorFirstNameInvalid)
        case "LASTNAME_INVALID":
            return String(localized: .profileErrorLastNameInvalid)
        case "ABOUT_TOO_LONG":
            return String(localized: .profileErrorBioTooLong)
        case "PHOTO_CONTENT_TYPE_INVALID", "PHOTO_EXT_INVALID", "PHOTO_FILE_MISSING":
            return String(localized: .profileErrorPhotoUnsupported)
        case "PHOTO_CROP_SIZE_SMALL", "PHOTO_INVALID_DIMENSIONS":
            return String(localized: .profileErrorPhotoTooSmall)
        case "IMAGE_PROCESS_FAILED":
            return String(localized: .profileErrorPhotoProcessing)
        default:
            return telegramErrorDescription(error)
        }
    }

    @MainActor private func loadProfile() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let user = try await service.getMe()
            let profile = await LoadedProfile(
                firstName: user.firstName,
                lastName: user.lastName,
                bio: (try? service.getUserFullInfo(userId: user.id))?.bio?.text ?? "",
                username: user.usernames?.editableUsername ?? "",
            )
            loaded = profile
            firstName = profile.firstName
            lastName = profile.lastName
            bio = profile.bio
            username = profile.username
            if let smallPhotoId = user.profilePhoto?.small.id {
                photoData = await downloadedPhotoData(fileId: smallPhotoId)
            }
        } catch {
            errorMessage = telegramErrorDescription(error)
        }
    }

    private func downloadedPhotoData(fileId: Int) async -> Data? {
        guard let file = try? await service.downloadFile(
            fileId: fileId,
            limit: 0,
            offset: 0,
            priority: 1,
            synchronous: true,
        ), file.local.isDownloadingCompleted, !file.local.path.isEmpty else { return nil }
        return try? Data(contentsOf: URL(filePath: file.local.path))
    }

    @MainActor private func loadPickedPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        pendingPhotoData = data
    }

    @MainActor private func save() async {
        guard let loaded, canSave else { return }

        // Catch obviously malformed usernames before the round-trip, mirroring Telegram-iOS's
        // local `_internal_checkAddressNameFormat`. TDLib has no personal-username availability
        // check (`checkChatUsername` is chats-only), so everything else is mapped from the error
        // `setUsername` throws.
        if username != loaded.username, let issue = Self.usernameFormatIssue(username) {
            errorMessage = issue.message
            return
        }

        isSaving = true
        defer { isSaving = false }
        do {
            if let pendingPhotoData {
                let fileURL = FileManager.default
                    .temporaryDirectory
                    .appending(path: "\(UUID().uuidString).jpeg")
                try pendingPhotoData.write(to: fileURL)
                defer { try? FileManager.default.removeItem(at: fileURL) }
                _ = try await service.setProfilePhoto(
                    isPublic: true,
                    photo: .inputChatPhotoStatic(.init(photo: .inputFileLocal(.init(path: fileURL.path)))),
                )
            }
            if firstName != loaded.firstName || lastName != loaded.lastName {
                _ = try await service.setName(firstName: firstName, lastName: lastName)
            }
            if bio != loaded.bio {
                _ = try await service.setBio(bio: bio)
            }
            if username != loaded.username {
                do {
                    _ = try await service.setUsername(username: username)
                } catch let error as TDLibKit.Error
                    where error.message.trimmingCharacters(in: .whitespacesAndNewlines) == "USERNAME_PURCHASE_AVAILABLE"
                {
                    // The username is already taken but listed for auction on Fragment. Any
                    // name/bio/photo edits above already went through, so reflect those and keep
                    // the sheet open with the Fragment offer rather than a cryptic raw error.
                    if let pendingPhotoData {
                        photoData = pendingPhotoData
                    }
                    pendingPhotoData = nil
                    self.loaded = LoadedProfile(
                        firstName: firstName,
                        lastName: lastName,
                        bio: bio,
                        username: loaded.username,
                    )
                    fragmentUsernameOffer = username
                    return
                }
            }
            if let pendingPhotoData {
                photoData = pendingPhotoData
            }
            pendingPhotoData = nil
            self.loaded = LoadedProfile(firstName: firstName, lastName: lastName, bio: bio, username: username)
            dismiss()
        } catch {
            errorMessage = Self.editProfileErrorMessage(error)
        }
    }
}

// MARK: - UsernameFormatIssue

private enum UsernameFormatIssue {
    case tooShort
    case startsWithNumber
    case startsWithUnderscore
    case endsWithUnderscore
    case invalidCharacters

    // MARK: Internal

    var message: String {
        switch self {
        case .tooShort:
            String(localized: .profileUsernameTooShort)
        case .startsWithNumber:
            String(localized: .profileUsernameStartsWithNumber)
        case .startsWithUnderscore:
            String(localized: .profileUsernameStartsWithUnderscore)
        case .endsWithUnderscore:
            String(localized: .profileUsernameEndsWithUnderscore)
        case .invalidCharacters:
            String(localized: .profileUsernameInvalidCharacters)
        }
    }
}

// MARK: - LoadedProfile

private struct LoadedProfile: Equatable {
    let firstName: String
    let lastName: String
    let bio: String
    let username: String
}

// MARK: - Image + profile photo decoding

private extension Image {
    /// The only platform branch in this file - a pixel decoder, not picker/UI logic. Kept local
    /// rather than touching `BetterTG/Extensions/Image+.swift`, which hard-codes `UIImage` and is
    /// iOS-only.
    init?(profilePhotoData data: Data) {
        #if os(iOS)
        guard let uiImage = UIImage(data: data) else { return nil }
        self.init(uiImage: uiImage)
        #else
        guard let nsImage = NSImage(data: data) else { return nil }
        self.init(nsImage: nsImage)
        #endif
    }
}
