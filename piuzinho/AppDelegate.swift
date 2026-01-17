//
//  AppDelegate.swift
//  piuzinho
//
//  Created by Marcos Albuquerque on 15/01/26.
//

import Cocoa
import AVFoundation
import Vision

@main
class AppDelegate: NSObject, NSApplicationDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {

    var window: NSWindow!
    var timer: Timer?
    
    let size = NSSize(width: 90, height: 90)
    let velocidade: CGFloat = 0.05
    
    var imageView: DraggableImageView!
    var isDragging = false
    var isHandGrabbing = false
    
    var captureSession = AVCaptureSession()
    var handPoseRequest = VNDetectHumanHandPoseRequest()
    
    var pointBuffer: [CGPoint] = []
    let bufferSize = 6
    var lastCursorPoint: CGPoint = .zero

    func applicationDidFinishLaunching(_ aNotification: Notification) {

        window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: 300, y: 300), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false)
        
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        window.isMovableByWindowBackground = false
        
        imageView = DraggableImageView(frame: NSRect(origin: .zero, size: size))
        imageView.image = NSImage(named: "piuzinhopiu")
        imageView.imageScaling = .scaleProportionallyUpOrDown
        
        imageView.appDelegate = self
        
        imageView.wantsLayer = true
        imageView.layer?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        imageView.layer?.position = CGPoint(
            x: size.width / 2,
            y: size.height / 2
        )
        window.contentView = imageView
        window.makeKeyAndOrderFront(nil)
        
        startFollowMouse()
        setupCamera()
    }
    
    func setupCamera() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted { self.startSession() }
            }
        default:
            return
        }
    }
    
    func startSession() {
        captureSession.beginConfiguration()
        guard let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            captureSession.commitConfiguration()
            return
        }
        
        do {
            let videoInput = try AVCaptureDeviceInput(device: videoDevice)
            if captureSession.canAddInput(videoInput) {
                captureSession.addInput(videoInput)
            }
        } catch {
            captureSession.commitConfiguration()
            return
        }
        
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "cameraQueue"))
        videoOutput.alwaysDiscardsLateVideoFrames = true
        
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }
        
        captureSession.commitConfiguration()
        
        DispatchQueue.global(qos: .userInteractive).async {
            self.captureSession.startRunning()
        }
    }
    
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        
        do {
            handPoseRequest.maximumHandCount = 1
            try handler.perform([handPoseRequest])
            
            guard let observation = handPoseRequest.results?.first else { return }
            
            let indexTipPoint = try observation.recognizedPoint(.indexTip)
            let thumbTipPoint = try observation.recognizedPoint(.thumbTip)
            
            if indexTipPoint.confidence > 0.5 && thumbTipPoint.confidence > 0.5 {
                
                let distance = hypot(indexTipPoint.location.x - thumbTipPoint.location.x,
                                     indexTipPoint.location.y - thumbTipPoint.location.y)
                
                let isPinching = distance < 0.05
                
                DispatchQueue.main.async {
                    self.handleHandGesture(point: indexTipPoint.location, isPinching: isPinching)
                }
            }
            
        } catch {
            print(error)
        }
    }
    
    func handleHandGesture(point: CGPoint, isPinching: Bool) {
        guard let screen = NSScreen.main else { return }
        let screenWidth = screen.frame.width
        let screenHeight = screen.frame.height
        
        let mouseX = (1 - point.x) * screenWidth
        let mouseY = (1 - point.y) * screenHeight
        
        let windowX = (1 - point.x) * screenWidth
        let windowY = point.y * screenHeight
        
        let rawMousePoint = CGPoint(x: mouseX, y: mouseY)
        pointBuffer.append(rawMousePoint)
        if pointBuffer.count > bufferSize { pointBuffer.removeFirst() }
        
        let avgMouseX = pointBuffer.map { $0.x }.reduce(0, +) / CGFloat(pointBuffer.count)
        let avgMouseY = pointBuffer.map { $0.y }.reduce(0, +) / CGFloat(pointBuffer.count)
        let smoothedMousePoint = CGPoint(x: avgMouseX, y: avgMouseY)
        
        let dx = smoothedMousePoint.x - lastCursorPoint.x
        let dy = smoothedMousePoint.y - lastCursorPoint.y
        if sqrt(dx*dx + dy*dy) > 2.0 {
            CGWarpMouseCursorPosition(smoothedMousePoint)
            lastCursorPoint = smoothedMousePoint
        }
        
        if isPinching {
            isHandGrabbing = true
            isDragging = true
            
            let targetWinY = screenHeight - smoothedMousePoint.y - (size.height / 2)
            let targetWinX = smoothedMousePoint.x - (size.width / 2)
            
            window.setFrameOrigin(CGPoint(x: targetWinX, y: targetWinY))
            
            updateFacingDirection(mouseX: smoothedMousePoint.x)
            
        } else {
            isHandGrabbing = false
            if imageView.initialOffset == nil {
                isDragging = false
            }
        }
    }

    func startFollowMouse() {
        timer = Timer.scheduledTimer(
            timeInterval: 0.015,
            target: self,
            selector: #selector(updatePosition),
            userInfo: nil,
            repeats: true)
    }
    
    func updateFacingDirection(mouseX: CGFloat) {
        let piuzinhoCenterX = window.frame.midX
        
        if mouseX > piuzinhoCenterX {
            let transform = CGAffineTransform(translationX: size.width, y: 0).scaledBy(x: -1, y: 1)
            imageView.layer?.setAffineTransform(transform)
        } else {
            imageView.layer?.setAffineTransform(.identity)
        }
    }
    
    @objc func updatePosition() {
        if isDragging { return }
        
        guard NSScreen.main != nil else { return }
        
        let mouseLoc = NSEvent.mouseLocation
        
        let targetX = mouseLoc.x - size.width / 2
        let targetY = mouseLoc.y - size.height / 2
        
        let currentOrigin = window.frame.origin
        
        let newX = currentOrigin.x + (targetX - currentOrigin.x) * velocidade
        let newY = currentOrigin.y + (targetY - currentOrigin.y) * velocidade
        
        window.setFrameOrigin(CGPoint(x: newX, y: newY))
        
        updateFacingDirection(mouseX: mouseLoc.x)
    }

    func applicationWillTerminate(_ aNotification: Notification) {
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }
}

class DraggableImageView: NSImageView {
    
    weak var appDelegate: AppDelegate?
    var initialOffset: NSPoint?
    
    override func mouseDown(with event: NSEvent) {
        appDelegate?.isDragging = true
        
        let windowOrigin = self.window!.frame.origin
        let mouseLocation = NSEvent.mouseLocation
        
        initialOffset = NSPoint(
            x: mouseLocation.x - windowOrigin.x,
            y: mouseLocation.y - windowOrigin.y
        )
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard let offset = initialOffset else { return }
        
        let currentMouseLocation = NSEvent.mouseLocation
        
        let newOrigin = CGPoint(
            x: currentMouseLocation.x - offset.x,
            y: currentMouseLocation.y - offset.y
        )
        
        self.window?.setFrameOrigin(newOrigin)
        appDelegate?.updateFacingDirection(mouseX: currentMouseLocation.x)
    }
    
    override func mouseUp(with event: NSEvent) {
        if let app = appDelegate, !app.isHandGrabbing {
            app.isDragging = false
        }
        initialOffset = nil
    }
}
