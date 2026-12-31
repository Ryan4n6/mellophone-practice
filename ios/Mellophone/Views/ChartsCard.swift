import PhotosUI
import StoreKit
import SwiftUI
import UniformTypeIdentifiers

/// The student's own charts: bring one in, open one, take one out.
///
/// It sits at the top of the Scales tab and not in a tab of its own. iOS shows
/// five tabs before it folds the rest into a "More" list, all five are taken,
/// and a part is the same kind of thing as a scale: something to play back and
/// follow.
struct ChartsCard: View {
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var metronome: Metronome
    @Environment(\.requestReview) private var requestReview
    @StateObject private var library = ChartLibrary.withSample()
    @StateObject private var player = PartPlayer()
    @State private var isPicking = false
    /// Pictures of the page (#98): the Photos picker, what was picked in it,
    /// and the name being asked for, since a photo carries none of its own.
    @State private var isPickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isNaming = false
    @State private var chartName = ""
    /// A photo is being flattened, which takes a second or two.
    @State private var isWorking = false
    /// How far the photo reader is, 0 to 1, or nil when it is not the one
    /// working. A first read is the best part of a minute, and a spinner
    /// that long looks stuck.
    @State private var reading: Double?
    @State private var opened: Chart?
    @State private var removing: Chart?
    @State private var message: String?
    #if DEBUG
    private static var didAutoOpen = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your Charts")
                .scaledFont(15, .bold)
                .foregroundStyle(Theme.text)
            // Says what works BEFORE anything is picked, because finding
            // out after digging through OneDrive is the worse order. Since
            // #49 an ePrint or a scan is read from its pixels, and since #98
            // a phone photo is flattened first and read the same way. How to
            // take one is said here, where it can still change the photo.
            Text("Add your part and hear how it goes: the PDF your director exported, an ePrint, a scan, or a photo of the page. For a photo, lay the page flat in good light and fill the picture with the music.")
                .scaledFont(12)
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(library.charts) { chart in
                row(chart)
            }

            if let message {
                Text(message)
                    .scaledFont(12)
                    .foregroundStyle(Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isWorking {
                HStack(spacing: 8) {
                    if reading == nil { ProgressView().tint(Theme.gold) }
                    Text("Reading the picture")
                        .scaledFont(12)
                        .foregroundStyle(Theme.textDim)
                    if let reading {
                        ProgressView(value: reading).tint(Theme.gold)
                    }
                }
            }

            // Two ways in. Files is where a director's PDF lands, and a
            // picture saved there too; Photos is where the picture a student
            // just took is, and it is not in Files at all, which is how Sam
            // came to say he could not add one (#98).
            Menu {
                Button {
                    message = nil
                    isPicking = true
                } label: {
                    Label("Choose a file", systemImage: "folder")
                }
                Button {
                    message = nil
                    isPickingPhotos = true
                } label: {
                    Label("Choose photos", systemImage: "photo.on.rectangle")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("Add a chart")
                }
                .scaledFont(14, .bold)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6).frame(minHeight: 46)
                .background(Theme.gold)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isWorking)

            // homr's licence asks that an app using it says so, in these words.
            if PhotoReader.isAvailable {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Photos are read on this device by homr, an open source music reader (AGPL-3.0).")
                    Text(verbatim: "Uses homr (https://github.com/liebharc/homr), licensed under AGPL-3.0")
                }
                .scaledFont(10)
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
        // The system picker, and nothing of ours. OneDrive shows up in it as a
        // location because OneDrive registers a File Provider, so the band's
        // folder is reachable with no sign-in, no account and no network code
        // in this app.
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                add(urls)
            case .failure(let error):
                Log.store.error("[CHARTS] the file picker failed: \(error.localizedDescription, privacy: .public)")
                message = PartModel.message(for: ImportError.cannotOpenFile)
            }
        }
        // The system's Photos picker. It runs outside the app and hands back
        // only what was picked, so there is no permission to ask for and the
        // app never sees the library. Ordered, because the order picked is
        // the order of the pages.
        .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 12,
                      selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current)
        .onChange(of: photos) { _, picked in
            guard !picked.isEmpty else { return }
            chartName = library.unusedName(String(localized: "My part"))
            isNaming = true
        }
        .alert("Name this chart", isPresented: $isNaming) {
            TextField("Name", text: $chartName)
            Button("Add") {
                let picked = photos
                photos = []
                addPictures(named: chartName) {
                    var pictures: [Data] = []
                    for item in picked {
                        if let data = try await item.loadTransferable(type: Data.self) { pictures.append(data) }
                    }
                    return pictures
                }
            }
            Button("Cancel", role: .cancel) { photos = [] }
        }
        .fullScreenCover(item: $opened, onDismiss: { ReviewPrompt.shared.ask(requestReview, after: "chart") }) { chart in
            PartView(chart: chart, onUnreadable: { library.remove($0) }, player: player)
            .environmentObject(prefs)
            // A cover does not inherit these on every iOS this runs on. The
            // chart needs the metronome to be able to stop it: see the note
            // check.
            .environmentObject(metronome)
            .preferredColorScheme(.dark)
        }
        .confirmationDialog(
            "Remove \(removing?.title ?? String(localized: "this chart"))?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let removing { library.remove(removing) }
                removing = nil
            }
        } message: {
            Text("This takes it out of the app. The original file is not touched.")
        }
        .onAppear {
            #if DEBUG
            // Opens a chart without the file picker, which a script cannot
            // drive, a PDF or a picture of the page:
            //   xcrun simctl launch booted com.massfeller.mellophone \
            //     -startTab scales -openChart /path/to/chart.pdf
            // Once per launch. This runs every time the tab comes back, and
            // without the flag closing the chart would reopen it.
            // A path with no leading slash is a file in the app's Documents,
            // which is how a picture is handed to a build on a real phone
            // (devicectl copies it there; the container's own path is not
            // known from outside):
            //   xcrun devicectl device process launch ... -openChart photo.png
            if !Self.didAutoOpen, let path = UserDefaults.standard.string(forKey: "openChart") {
                Self.didAutoOpen = true
                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : documents?.appendingPathComponent(path)
                if let url { add([url]) }
            }
            #endif
        }
    }

    /// What the file picker handed back. Each PDF is a chart; the pictures
    /// together are one chart, its pages in name order (a scanner app names
    /// them page 1, page 2), named for the first.
    private func add(_ urls: [URL]) {
        var first: Chart?
        for url in urls where !ChartLibrary.isPicture(url) {
            do {
                let chart = try library.add(from: url)
                first = first ?? chart
            } catch {
                message = PartModel.message(for: ImportError.cannotOpenFile)
            }
        }
        let pictures = urls.filter(ChartLibrary.isPicture)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard let cover = pictures.first else {
            opened = first
            return
        }
        addPictures(named: cover.deletingPathExtension().lastPathComponent) {
            try pictures.map(ChartLibrary.data(of:))
        }
    }

    /// Pictures into one chart, off the main thread, and the card says so
    /// while it runs. homr reads them (#100) where its models are in the
    /// build; a build without them falls back to the app's own reader (#98).
    private func addPictures(named name: String, load: @escaping () async throws -> [Data]) {
        isWorking = true
        let withEngine = PhotoReader.isAvailable
        reading = withEngine ? 0 : nil
        Task {
            do {
                let pictures = try await load()
                if withEngine {
                    let read = try await Task.detached(priority: .userInitiated) {
                        try PhotoReader.chart(from: pictures) { fraction in
                            Task { @MainActor in reading = max(reading ?? 0, fraction) }
                        }
                    }.value
                    opened = try library.add(pdf: read.pdf, named: name, reading: read.reading)
                } else {
                    Log.store.error("[CHARTS] the photo reader's models are not in this build, reading with the app's own reader")
                    let pdf = try await Task.detached(priority: .userInitiated) {
                        try PicturePages.chart(from: pictures)
                    }.value
                    opened = try library.add(pdf: pdf, named: name)
                }
            } catch {
                Log.store.error("[CHARTS] no chart made from pictures for \(name, privacy: .public): \(String(describing: error), privacy: .public)")
                // The reader's own reason where it gave one: "no music found"
                // tells a student to take the photo again, "cannot open" does not.
                message = PartModel.message(for: (error as? ImportError) ?? .cannotOpenFile)
            }
            reading = nil
            isWorking = false
        }
    }

    private func row(_ chart: Chart) -> some View {
        HStack(spacing: 8) {
            Button {
                message = nil
                opened = chart
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .foregroundStyle(Theme.gold)
                    Text(chart.title)
                        .scaledFont(14, .semibold)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .scaledFont(12, .semibold)
                        .foregroundStyle(Theme.textDim)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                removing = chart
            } label: {
                Image(systemName: "trash")
                    .scaledFont(14, .semibold)
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 44, height: 44)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(chart.title)")
        }
    }
}
