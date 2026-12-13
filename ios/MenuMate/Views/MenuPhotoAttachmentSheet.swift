import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

// MARK: - Live Camera Session Pipeline (strictly serialized on sessionQueue)

private final class CameraPipeline: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.menumate.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var pendingCapture: (@Sendable (UIImage?) -> Void)?

    func configureAndStart(
        onConfigured: @escaping @Sendable (_ available: Bool, _ maxZoom: CGFloat) -> Void,
        onRunningChanged: @escaping @Sendable (Bool) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo

                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    onConfigured(false, 1.0)
                    return
                }

                self.session.addInput(input)
                self.videoInput = input

                if self.session.canAddOutput(self.photoOutput) {
                    self.session.addOutput(self.photoOutput)
                    self.photoOutput.maxPhotoQualityPrioritization = .balanced
                }

                self.session.commitConfiguration()
                self.isConfigured = true
                let maxZ = min(max(device.activeFormat.videoMaxZoomFactor, 1.0), 5.0)
                onConfigured(true, maxZ)
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
            onRunningChanged(true)
        }
    }

    func stop(onStopped: @escaping @Sendable () -> Void) {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            onStopped()
        }
    }

    func switchCamera(
        to targetPosition: AVCaptureDevice.Position,
        onSwitched: @escaping @Sendable (_ isFront: Bool, _ maxZoom: CGFloat) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self,
                  let newDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: targetPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            if let old = self.videoInput {
                self.session.removeInput(old)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
            } else if let old = self.videoInput, self.session.canAddInput(old) {
                self.session.addInput(old)
            }
            self.session.commitConfiguration()

            let maxZ = min(max(newDevice.activeFormat.videoMaxZoomFactor, 1.0), 5.0)
            onSwitched(targetPosition == .front, maxZ)
        }
    }

    func setZoom(_ clamped: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func focus(at normalizedPoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = normalizedPoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = normalizedPoint
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func capturePhoto(
        flashMode: AVCaptureDevice.FlashMode,
        completion: @escaping @Sendable (UIImage?) -> Void
    ) {
        sessionQueue.async { [weak self] in
            guard let self else {
                completion(nil)
                return
            }
            self.pendingCapture = completion
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image: UIImage?
        if error == nil, let data = photo.fileDataRepresentation() {
            image = UIImage(data: data)
        } else {
            image = nil
        }
        sessionQueue.async { [weak self] in
            let cb = self?.pendingCapture
            self?.pendingCapture = nil
            cb?(image)
        }
    }
}

// MARK: - Live Camera Session Controller (shared between grid tile & full-screen viewfinder)

@MainActor
@Observable
final class LiveCameraController {
    private let pipeline = CameraPipeline()

    /// The only preview layer of the session. It is attached before the session is configured and
    /// moved between the grid tile and the full-screen viewfinder, so the capture graph never changes on the main thread.
    @ObservationIgnored let previewView = CameraPreviewUIView()

    var isAuthorized = false
    var authorizationDenied = false
    var isAvailable = false
    var isRunning = false
    var isUsingFrontCamera = false
    var flashMode: AVCaptureDevice.FlashMode = .auto
    var zoomFactor: CGFloat = 1.0
    var maxZoomFactor: CGFloat = 5.0
    var isCapturing = false

    func start() {
        #if targetEnvironment(simulator)
        isAvailable = false
        isAuthorized = false
        isRunning = false
        return
        #else
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            isAuthorized = true
            authorizationDenied = false
            attachPreviewIfNeeded()
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    self.isAuthorized = granted
                    self.authorizationDenied = !granted
                    if granted {
                        self.attachPreviewIfNeeded()
                        self.configureAndStart()
                    }
                }
            }
        case .denied, .restricted:
            isAuthorized = false
            authorizationDenied = true
        @unknown default:
            isAuthorized = false
            authorizationDenied = true
        }
        #endif
    }

    func stop() {
        pipeline.stop { [weak self] in
            Task { @MainActor in
                self?.isRunning = false
            }
        }
    }

    private func attachPreviewIfNeeded() {
        if previewView.previewLayer.session == nil {
            previewView.previewLayer.session = pipeline.session
        }
    }

    private func configureAndStart() {
        pipeline.configureAndStart(
            onConfigured: { [weak self] available, maxZ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isAvailable = available
                    if available {
                        self.maxZoomFactor = maxZ
                    }
                }
            },
            onRunningChanged: { [weak self] running in
                Task { @MainActor in
                    self?.isRunning = running
                }
            }
        )
    }

    func cycleFlashMode() {
        switch flashMode {
        case .auto: flashMode = .on
        case .on: flashMode = .off
        case .off: flashMode = .auto
        @unknown default: flashMode = .auto
        }
    }

    func toggleCameraPosition() {
        guard isAvailable else { return }
        let targetPosition: AVCaptureDevice.Position = isUsingFrontCamera ? .back : .front
        pipeline.switchCamera(to: targetPosition) { [weak self] isFront, maxZ in
            Task { @MainActor in
                guard let self else { return }
                self.isUsingFrontCamera = isFront
                self.zoomFactor = 1.0
                self.maxZoomFactor = maxZ
            }
        }
    }

    func setZoom(_ factor: CGFloat) {
        let clamped = min(max(factor, 1.0), maxZoomFactor)
        zoomFactor = clamped
        pipeline.setZoom(clamped)
    }

    func focus(at normalizedPoint: CGPoint) {
        pipeline.focus(at: normalizedPoint)
    }

    func capturePhoto(completion: @escaping @MainActor (UIImage?) -> Void) {
        guard isAvailable, isRunning, !isCapturing else {
            completion(nil)
            return
        }
        isCapturing = true
        let desiredFlash = flashMode
        pipeline.capturePhoto(flashMode: desiredFlash) { [weak self] image in
            Task { @MainActor in
                self?.isCapturing = false
                completion(image)
            }
        }
    }
}

// MARK: - Live Camera Preview UIViewRepresentable

final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Hosts the controller's shared preview view while `isActive`; an inactive host stays black.
struct LiveCameraPreviewView: UIViewRepresentable {
    let controller: LiveCameraController
    let isActive: Bool

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.backgroundColor = .black
        host.clipsToBounds = true
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        let preview = controller.previewView
        guard isActive, preview.superview !== host else { return }
        UIView.performWithoutAnimation {
            preview.frame = host.bounds
            preview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(preview)
        }
    }
}

// MARK: - Photo Library Loader

@MainActor
@Observable
final class RecentPhotosModel {
    var assets: [PHAsset] = []
    var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    let imageManager = PHCachingImageManager()

    func load() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        status = current
        switch current {
        case .authorized, .limited:
            fetchAssets()
        case .notDetermined:
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] newStatus in
                Task { @MainActor in
                    guard let self else { return }
                    self.status = newStatus
                    if newStatus == .authorized || newStatus == .limited {
                        self.fetchAssets()
                    }
                }
            }
        case .denied, .restricted:
            assets = []
        @unknown default:
            assets = []
        }
    }

    func fetchAssets() {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        opts.fetchLimit = 120
        let result = PHAsset.fetchAssets(with: opts)
        var list: [PHAsset] = []
        list.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            list.append(asset)
        }
        assets = list
    }

    func loadFullImage(for asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            var resumed = false
            imageManager.requestImage(
                for: asset,
                targetSize: CGSize(width: 2400, height: 2400),
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded, !resumed {
                    resumed = true
                    continuation.resume(returning: image)
                }
            }
        }
    }
}

// MARK: - Square Photo Thumbnail Cell

private struct PhotoGridCell: View {
    let asset: PHAsset
    let imageManager: PHCachingImageManager
    let isLoading: Bool
    let onTap: () -> Void

    @State private var thumbnail: UIImage?

    var body: some View {
        Button {
            Haptics.light()
            onTap()
        } label: {
            GeometryReader { geo in
                let side = geo.size.width
                ZStack {
                    Color(.secondarySystemFill)
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: side)
                            .clipped()
                            // A cropped photo still hit-tests at its full size and would catch taps on its neighbours.
                            .allowsHitTesting(false)
                    }
                    if isLoading {
                        Color.black.opacity(0.35)
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(width: side, height: side)
                .clipped()
                .task(id: asset.localIdentifier) {
                    let scale = UIScreen.main.scale
                    let target = CGSize(width: max(side, 120) * scale, height: max(side, 120) * scale)
                    let options = PHImageRequestOptions()
                    options.deliveryMode = .opportunistic
                    options.resizeMode = .fast
                    options.isNetworkAccessAllowed = true
                    imageManager.requestImage(
                        for: asset,
                        targetSize: target,
                        contentMode: .aspectFill,
                        options: options
                    ) { img, _ in
                        if let img {
                            Task { @MainActor in
                                self.thumbnail = img
                            }
                        }
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Telegram-Style Bottom Sheet + Smooth Full-Screen Camera Morph

struct MenuPhotoAttachmentOverlay: View {
    @Binding var isPresented: Bool
    var onImagePicked: (UIImage) -> Void
    var onSampleMenu: () -> Void

    @State private var camera = LiveCameraController()
    @State private var photos = RecentPhotosModel()
    @State private var isSheetVisible = false
    @State private var isDismissing = false
    @State private var isSheetExpanded = false
    @State private var dragOffset: CGFloat = 0
    @State private var loadingAssetId: String?

    // Full-screen camera morph state
    @State private var cameraTileFrame: CGRect = .zero
    @State private var isCameraFullScreen = false
    @State private var isPreviewInFullScreen = false
    @State private var showFullScreenControls = false
    @State private var shutterFlashOpacity: Double = 0
    @State private var focusPoint: CGPoint?
    @State private var focusIndicatorOpacity: Double = 0
    @State private var basePinchZoom: CGFloat = 1.0
    @State private var showSystemPhotosPicker = false
    @State private var fallbackPickerItem: PhotosPickerItem?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        GeometryReader { rootGeo in
            // The content below ignores the safe area, so lay it out against the full screen.
            let insets = rootGeo.safeAreaInsets
            let screenSize = CGSize(
                width: rootGeo.size.width + insets.leading + insets.trailing,
                height: rootGeo.size.height + insets.top + insets.bottom
            )
            let topInset = insets.top
            let bottomInset = insets.bottom
            let sideInset = max(insets.leading, insets.trailing)
            let collapsedHeight = min(screenSize.height * 0.62, 540)
            let expandedHeight = screenSize.height - topInset - 14
            let targetHeight = isSheetExpanded ? expandedHeight : collapsedHeight

            ZStack(alignment: .bottom) {
                // Dimmed backdrop
                Color.black
                    .opacity(isSheetVisible ? (isCameraFullScreen ? 1.0 : 0.42) : 0)
                    .ignoresSafeArea()
                    .onTapGesture {
                        if !isCameraFullScreen {
                            dismissOverlay()
                        }
                    }

                // Bottom Sheet Container (Telegram-style 3-column photo grid)
                VStack(spacing: 0) {
                    sheetGrabberAndHeader
                        .padding(.horizontal, sideInset)
                        .contentShape(Rectangle())
                        .gesture(sheetDragGesture)
                    Divider().opacity(0.45)

                    ScrollView {
                        VStack(spacing: 10) {
                            if photos.status == .limited {
                                limitedLibraryBanner
                            }

                            LazyVGrid(columns: gridColumns, spacing: 2) {
                                // Cell 0: Live Camera Tile
                                liveCameraTile
                                    .background(
                                        GeometryReader { tileGeo in
                                            Color.clear
                                                .onAppear {
                                                    cameraTileFrame = tileGeo.frame(in: .named("photoSheetRoot"))
                                                }
                                                .onChange(of: tileGeo.frame(in: .named("photoSheetRoot"))) { _, newFrame in
                                                    if !isCameraFullScreen {
                                                        cameraTileFrame = newFrame
                                                    }
                                                }
                                        }
                                    )

                                // Cells 1..N: Square Recent Photos
                                ForEach(photos.assets, id: \.localIdentifier) { asset in
                                    PhotoGridCell(
                                        asset: asset,
                                        imageManager: photos.imageManager,
                                        isLoading: loadingAssetId == asset.localIdentifier
                                    ) {
                                        guard loadingAssetId == nil else { return }
                                        loadingAssetId = asset.localIdentifier
                                        Task {
                                            let img = await photos.loadFullImage(for: asset)
                                            loadingAssetId = nil
                                            if let img {
                                                deliverImage(img)
                                            }
                                        }
                                    }
                                }
                            }

                            if photos.status == .denied || photos.status == .restricted {
                                photoPermissionCard
                                    .padding(.horizontal, 16)
                                    .padding(.top, 10)
                            } else if photos.assets.isEmpty && (photos.status == .authorized || photos.status == .limited) {
                                Text(L10n.t("No photos in library yet", ru: "В галерее пока нет фото", ko: "사진 보관함에 사진이 없어요"))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 18)
                            }
                        }
                        .padding(.bottom, bottomInset + 20)
                        .padding(.horizontal, sideInset)
                    }
                    .scrollIndicators(.hidden)
                }
                .frame(maxWidth: .infinity)
                .frame(height: min(expandedHeight, targetHeight - min(0, dragOffset)))
                .background(Color(.systemBackground))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
                .shadow(color: .black.opacity(0.18), radius: 22, y: -4)
                .offset(y: isSheetVisible ? max(0, dragOffset) : screenSize.height)
                .opacity(isCameraFullScreen ? 0 : 1)
                .accessibilityAddTraits(.isModal)

                // Hero-expanding Full-Screen Native Camera Overlay
                if isCameraFullScreen {
                    expandingCameraLayer(screenSize: screenSize, topInset: topInset, bottomInset: bottomInset, sideInset: sideInset)
                }
            }
            .coordinateSpace(name: "photoSheetRoot")
            .ignoresSafeArea()
            .statusBarHidden(isCameraFullScreen)
            .onAppear {
                camera.start()
                photos.load()
                withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                    isSheetVisible = true
                }
            }
            .onDisappear {
                camera.stop()
            }
            .photosPicker(isPresented: $showSystemPhotosPicker, selection: $fallbackPickerItem, matching: .images)
            .onChange(of: fallbackPickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    defer { fallbackPickerItem = nil }
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        deliverImage(img)
                    }
                }
            }
        }
    }

    // MARK: - Sheet Header

    private var sheetGrabberAndHeader: some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color(.tertiaryLabel))
                .frame(width: 38, height: 5)
                .padding(.top, 9)

            ZStack {
                HStack {
                    Button {
                        Haptics.light()
                        dismissOverlay()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .background(Color(.secondarySystemFill), in: Circle())
                    }
                    .accessibilityLabel(L10n.t("Close", ru: "Закрыть", ko: "닫기"))

                    Spacer()

                    Button {
                        Haptics.medium()
                        dismissOverlay {
                            onSampleMenu()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L10n.t("Sample", ru: "Пример", ko: "샘플"))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Theme.greenDark)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.green.opacity(0.14), in: Capsule())
                    }
                    .accessibilityLabel(L10n.t("Try sample Korean menu", ru: "Попробовать пример корейского меню", ko: "샘플 한국 메뉴 체험"))
                }

                Text(L10n.t("Menu Photo", ru: "Фото меню", ko: "메뉴 사진"))
                    .font(.headline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .contentShape(Rectangle())
    }

    // MARK: - Cell 0: Live Camera Tile

    private var liveCameraTile: some View {
        Button {
            Haptics.medium()
            openFullScreenCamera()
        } label: {
            ZStack {
                if camera.isAvailable && camera.isAuthorized {
                    LiveCameraPreviewView(controller: camera, isActive: !isPreviewInFullScreen)
                } else {
                    LinearGradient(
                        colors: [Color(red: 0.11, green: 0.14, blue: 0.12), Color(red: 0.06, green: 0.08, blue: 0.07)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                // Subtle dark scrim + centered native camera badge (just like Telegram)
                Color.black.opacity(camera.isAvailable && camera.isAuthorized ? 0.16 : 0.05)

                VStack(spacing: 6) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)

                    if !camera.isAvailable || !camera.isAuthorized {
                        Text(L10n.t("Camera", ru: "Камера", ko: "카메라"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.88))
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipped()
            .opacity(isCameraFullScreen ? 0 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t("Open live camera", ru: "Открыть камеру", ko: "카메라 열기"))
    }

    // MARK: - Full-Screen Morphing Camera Layer

    @ViewBuilder
    private func expandingCameraLayer(screenSize: CGSize, topInset: CGFloat, bottomInset: CGFloat, sideInset: CGFloat) -> some View {
        let isLandscape = screenSize.width > screenSize.height
        let activeRect = isCameraFullScreen
            ? CGRect(origin: .zero, size: screenSize)
            : cameraTileFrame
        let cornerRadius: CGFloat = isCameraFullScreen ? 0 : 0

        if isCameraFullScreen {
            ZStack {
                // Live viewfinder or graceful simulator placeholder
                if camera.isAvailable && camera.isAuthorized {
                    LiveCameraPreviewView(controller: camera, isActive: isPreviewInFullScreen)
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Color(red: 0.09, green: 0.12, blue: 0.10), Color.black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        VStack(spacing: 12) {
                            Image(systemName: camera.authorizationDenied ? "camera.fill.badge.ellipsis" : "camera.viewfinder")
                                .font(.system(size: 52, weight: .light))
                                .foregroundStyle(.white.opacity(0.82))
                            Text(
                                camera.authorizationDenied
                                    ? L10n.t("Allow camera access in Settings", ru: "Разрешите доступ к камере в Настройках", ko: "설정에서 카메라 접근을 허용해 주세요")
                                    : L10n.t("Live camera preview appears on iPhone", ru: "Живая камера работает на iPhone", ko: "실시간 카메라는 iPhone에서 작동해요")
                            )
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                            if camera.authorizationDenied {
                                Button(L10n.t("Open Settings", ru: "Открыть Настройки", ko: "설정 열기")) {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(Theme.green, in: Capsule())
                                .padding(.top, 4)
                            }
                        }
                        // Keeps the message clear of the zoom pills and shutter on a short landscape screen.
                        .padding(.bottom, isLandscape ? 150 : 0)
                    }
                }

                // Tap-to-focus & pinch-to-zoom layer
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                let loc = value.location
                                focusPoint = loc
                                focusIndicatorOpacity = 1
                                let nx = max(0, min(1, loc.x / max(screenSize.width, 1)))
                                let ny = max(0, min(1, loc.y / max(screenSize.height, 1)))
                                camera.focus(at: CGPoint(x: nx, y: ny))
                                Haptics.light()
                                withAnimation(.easeOut(duration: 0.6).delay(0.35)) {
                                    focusIndicatorOpacity = 0
                                }
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                camera.setZoom(basePinchZoom * value)
                            }
                            .onEnded { _ in
                                basePinchZoom = camera.zoomFactor
                            }
                    )
                    .allowsHitTesting(camera.isAvailable && camera.isAuthorized)

                // Focus reticle
                if let pt = focusPoint, focusIndicatorOpacity > 0.01 {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Theme.green, lineWidth: 1.8)
                        .frame(width: 72, height: 72)
                        .position(pt)
                        .opacity(focusIndicatorOpacity)
                        .allowsHitTesting(false)
                }

                // White shutter flash
                Color.white
                    .opacity(shutterFlashOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // Native Camera Top & Bottom Controls
                VStack {
                    // Top bar: Close + Flash
                    HStack {
                        Button {
                            Haptics.light()
                            closeFullScreenCamera()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .accessibilityLabel(L10n.t("Back to photos", ru: "Назад к фото", ko: "사진으로 돌아가기"))

                        Spacer()

                        Button {
                            Haptics.light()
                            camera.cycleFlashMode()
                        } label: {
                            Image(systemName: flashIconName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(camera.flashMode == .on ? Color.yellow : .white)
                                .frame(width: 42, height: 42)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .accessibilityLabel(L10n.t("Flash", ru: "Вспышка", ko: "플래시"))
                    }
                    .padding(.horizontal, 20 + sideInset)
                    .padding(.top, topInset + 12)

                    Spacer()

                    // Zoom pills (1x / 2x)
                    HStack(spacing: 10) {
                        ForEach([1.0, 2.0], id: \.self) { z in
                            let selected = abs(camera.zoomFactor - z) < 0.25
                            Button {
                                Haptics.light()
                                camera.setZoom(z)
                                basePinchZoom = z
                            } label: {
                                Text("\(Int(z))×")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(selected ? Color.yellow : .white)
                                    .frame(width: 34, height: 34)
                                    .background(.black.opacity(selected ? 0.62 : 0.36), in: Circle())
                            }
                        }
                    }
                    .padding(.bottom, 18)

                    // Native Bottom Shutter Row
                    HStack {
                        // Left: back to photo grid button
                        Button {
                            Haptics.light()
                            closeFullScreenCamera()
                        } label: {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .accessibilityLabel(L10n.t("Photo library", ru: "Галерея", ko: "사진 보관함"))

                        Spacer()

                        // Center: Native iOS Dual-Ring Shutter Button
                        Button {
                            Haptics.medium()
                            triggerShutter()
                        } label: {
                            ZStack {
                                Circle()
                                    .stroke(.white, lineWidth: 4)
                                    .frame(width: 76, height: 76)
                                Circle()
                                    .fill(.white)
                                    .frame(width: camera.isCapturing ? 56 : 64, height: camera.isCapturing ? 56 : 64)
                                    .animation(.spring(response: 0.18, dampingFraction: 0.7), value: camera.isCapturing)
                            }
                        }
                        .buttonStyle(BouncyButtonStyle(scale: 0.92))
                        .accessibilityLabel(L10n.t("Take photo", ru: "Сфотографировать", ko: "사진 촬영"))

                        Spacer()

                        // Right: Flip Camera
                        Button {
                            Haptics.light()
                            camera.toggleCameraPosition()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(.white.opacity(0.18), in: Circle())
                        }
                        .accessibilityLabel(L10n.t("Switch camera", ru: "Переключить камеру", ko: "카메라 전환"))
                    }
                    .padding(.horizontal, 30 + sideInset)
                    .padding(.bottom, max(bottomInset, 20) + (isLandscape ? 4 : 18))
                }
                .opacity(showFullScreenControls ? 1 : 0)
            }
            .frame(width: max(1, activeRect.width), height: max(1, activeRect.height))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .position(x: activeRect.midX, y: activeRect.midY)
            .accessibilityAddTraits(.isModal)
            .transition(
                .asymmetric(
                    insertion: .scale(scale: 0.34, anchor: UnitPoint(
                        x: max(0.05, min(0.95, cameraTileFrame.midX / max(screenSize.width, 1))),
                        y: max(0.05, min(0.95, cameraTileFrame.midY / max(screenSize.height, 1)))
                    )).combined(with: .opacity),
                    removal: .scale(scale: 0.34, anchor: UnitPoint(
                        x: max(0.05, min(0.95, cameraTileFrame.midX / max(screenSize.width, 1))),
                        y: max(0.05, min(0.95, cameraTileFrame.midY / max(screenSize.height, 1)))
                    )).combined(with: .opacity)
                )
            )
            .zIndex(20)
        }
    }

    private var flashIconName: String {
        switch camera.flashMode {
        case .auto: return "bolt.badge.automatic.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        @unknown default: return "bolt.badge.automatic.fill"
        }
    }

    // MARK: - Limited / Denied Library Helpers

    private var limitedLibraryBanner: some View {
        HStack(spacing: 10) {
            Text(L10n.t("Showing selected photos", ru: "Показаны выбранные фото", ko: "선택한 사진만 표시 중"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(L10n.t("Choose more", ru: "Выбрать ещё", ko: "더 선택")) {
                presentLimitedLibraryPicker()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.greenDark)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var photoPermissionCard: some View {
        VStack(spacing: 10) {
            Text(L10n.t(
                "Allow photo library access to see your recent photos right here.",
                ru: "Разрешите доступ к фото, чтобы недавние снимки сразу отображались в сетке.",
                ko: "최근 사진을 바로 보려면 사진 보관함 접근을 허용해 주세요."
            ))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button(L10n.t("System Picker", ru: "Выбрать фото", ko: "사진 선택")) {
                    showSystemPhotosPicker = true
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Theme.green, in: Capsule())

                Button(L10n.t("Settings", ru: "Настройки", ko: "설정")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.greenDark)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Theme.green.opacity(0.14), in: Capsule())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Actions & Gestures

    private var sheetDragGesture: some Gesture {
        // Global space: the header moves with the drag, so local translation would feed back into itself.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                guard !isCameraFullScreen, !isDismissing else { return }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                guard !isCameraFullScreen, !isDismissing else { return }
                let dy = value.translation.height
                let velocity = value.predictedEndTranslation.height - dy
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    // A flick only counts once the finger has clearly moved, so a brush of the handle snaps back.
                    if dy < -70 || (dy < -40 && velocity < -260) {
                        isSheetExpanded = true
                        dragOffset = 0
                    } else if dy > 130 || (dy > 40 && velocity > 380) {
                        if isSheetExpanded && dy < 220 {
                            isSheetExpanded = false
                            dragOffset = 0
                        } else {
                            dismissOverlay()
                        }
                    } else {
                        dragOffset = 0
                    }
                }
            }
    }

    /// Lets the user extend the limited selection, then refreshes the grid.
    private func presentLimitedLibraryPicker() {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else {
            showSystemPhotosPicker = true
            return
        }
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in
            Task { @MainActor in photos.fetchAssets() }
        }
    }

    private func openFullScreenCamera() {
        isPreviewInFullScreen = true
        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
            isCameraFullScreen = true
        }
        withAnimation(.easeOut(duration: 0.22).delay(0.14)) {
            showFullScreenControls = true
        }
    }

    private func closeFullScreenCamera() {
        withAnimation(.easeOut(duration: 0.14)) {
            showFullScreenControls = false
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
            isCameraFullScreen = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) {
            if !isCameraFullScreen {
                isPreviewInFullScreen = false
            }
        }
    }

    private func triggerShutter() {
        withAnimation(.easeOut(duration: 0.08)) {
            shutterFlashOpacity = 0.72
        }
        withAnimation(.easeOut(duration: 0.24).delay(0.08)) {
            shutterFlashOpacity = 0
        }

        if camera.isAvailable && camera.isAuthorized {
            camera.capturePhoto { image in
                if let image {
                    deliverImage(image)
                }
            }
        } else {
            // Simulator or no hardware camera fallback: open system picker
            closeFullScreenCamera()
            showSystemPhotosPicker = true
        }
    }

    private func deliverImage(_ image: UIImage) {
        guard isSheetVisible else { return }
        dismissOverlay {
            onImagePicked(image)
        }
    }

    private func dismissOverlay(completion: (() -> Void)? = nil) {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
            showFullScreenControls = false
            isCameraFullScreen = false
            isSheetVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            guard isPresented else { return }
            isPresented = false
            completion?()
        }
    }
}
