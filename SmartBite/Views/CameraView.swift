import AVFoundation
import SwiftUI
import PhotosUI

struct CameraView: View {
    @StateObject private var cameraManager = CameraManager()
    @State private var showingReview = false
    @State private var selectedPhotoIndex = 0
    @State private var uploads: [PhotosPickerItem] = []
    @State private var uploadError: String?
    var body: some View {
        ZStack {
            BiteStyle.ink.ignoresSafeArea()
            if cameraManager.isSessionRunning { CameraPreview(session: cameraManager.session).ignoresSafeArea() }
            VStack(spacing: 24) {
                HStack { Text("Scan").font(BiteStyle.title); Spacer(); Label("Flash off", systemImage: "bolt.slash.fill").font(.caption.weight(.semibold)) }
                GeometryReader { geometry in
                    ScanCorners().stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: max(1, geometry.size.width - 24), height: max(1, geometry.size.height - 48))
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }.padding(.horizontal, 8).accessibilityHidden(true)
                if cameraManager.authorizationStatus == .denied {
                    Button("Enable camera in Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }.foregroundStyle(.white)
                }
                Text("Fit one shelf in the frame").font(.subheadline)
                HStack {
                    PhotosPicker(selection: $uploads, maxSelectionCount: max(1, 3 - cameraManager.capturedImages.count), matching: .images) { VStack(spacing: 6) { Image(systemName: "square.and.arrow.up").font(.system(size: 22)); Text("Upload").font(.caption.bold()) }.frame(width: 80, height: 60) }.disabled(cameraManager.capturedImages.count >= 3)
                    Spacer()
                    Button { cameraManager.capturePhoto() } label: {
                        Circle().fill(.white).frame(width: 66, height: 66).padding(5).overlay(Circle().stroke(.white, lineWidth: 3))
                    }.disabled(!cameraManager.isSessionRunning || cameraManager.capturedImages.count >= 3).opacity(cameraManager.isSessionRunning ? 1 : 0.5).accessibilityLabel("Take photo")
                    Spacer()
                    Button { selectedPhotoIndex = max(0, cameraManager.capturedImages.count - 1); showingReview = true } label: {
                        VStack(spacing: 6) { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 22)); Text("\(cameraManager.capturedImages.count) photos").font(.caption.bold()) }.frame(width: 80, height: 60)
                    }.disabled(cameraManager.capturedImages.isEmpty)
                }.padding(.bottom, 16)
            }.padding(.horizontal, 24).padding(.top, 8)
        }.foregroundStyle(.white).tint(.white)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(BiteStyle.ink, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { cameraManager.checkAuthorization() }
            .onChange(of: uploads) { _, items in
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            if cameraManager.capturedImages.count < 3 { cameraManager.capturedImages.append(IdentifiableImage(image: image)) }
                        } else { uploadError = "One photo couldn’t be opened. Please try another." }
                    }
                    uploads = []
                    if !cameraManager.capturedImages.isEmpty { selectedPhotoIndex = cameraManager.capturedImages.count - 1; showingReview = true }
                }
            }
            .alert("Photo upload", isPresented: Binding(get: { uploadError != nil }, set: { if !$0 { uploadError = nil } })) { Button("OK") { uploadError = nil } } message: { Text(uploadError ?? "") }
            .fullScreenCover(isPresented: $showingReview) { NavigationStack { ReviewPhotosView(images: $cameraManager.capturedImages, selectedIndex: $selectedPhotoIndex, isPresented: $showingReview) }.tint(BiteStyle.green) }
    }
}
struct ScanCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let length: CGFloat = 34
        for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0), (rect.minX, rect.maxY, 1.0, -1.0), (rect.maxX, rect.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x, y: y + dy * length)); p.addLine(to: CGPoint(x: x, y: y + dy * 12))
            p.addQuadCurve(to: CGPoint(x: x + dx * 12, y: y), control: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + dx * length, y: y))
        }
        return p
    }
}
