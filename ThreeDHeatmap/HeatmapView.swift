//
//  HeatmapView.swift
//  ThreeDHeatmap
//
//  Created by linghugoogle on 2025/9/30.
//

import SwiftUI
import MetalKit

struct HeatmapView: UIViewRepresentable {
    @Binding var gesturesEnabled: Bool
    
    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.clearColor = MTLClearColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.sampleCount = 4 // 启用4x多重采样抗锯齿
        
        // 设置透明背景相关属性
        mtkView.isOpaque = false
        mtkView.backgroundColor = UIColor.clear
        
        // 启用深度测试
        mtkView.clearDepth = 1.0
        
        if let renderer = MetalRenderer(device: mtkView.device!) {
            mtkView.delegate = renderer
            context.coordinator.renderer = renderer
        }
        
        // 添加手势识别
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        let pinchGesture = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        
        mtkView.addGestureRecognizer(panGesture)
        mtkView.addGestureRecognizer(pinchGesture)
        
        return mtkView
    }
    
    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.renderer?.gesturesEnabled = gesturesEnabled
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject {
        var parent: HeatmapView
        var renderer: MetalRenderer?
        private var lastPanPoint: CGPoint = .zero
        private var isPanning = false
        
        // 惯性相关
        private var panVelocityTracker: [CGPoint] = []
        private var panTimeTracker: [CFTimeInterval] = []
        private let maxVelocitySamples = 5
        
        init(_ parent: HeatmapView) {
            self.parent = parent
        }
        
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let renderer = renderer, renderer.gesturesEnabled else { return }
            guard let view = gesture.view else { return }
            
            let currentPoint = gesture.location(in: view)
            let currentTime = CACurrentMediaTime()
            
            switch gesture.state {
            case .began:
                lastPanPoint = currentPoint
                isPanning = true
                
                // 重置速度追踪
                panVelocityTracker.removeAll()
                panTimeTracker.removeAll()
                
                // 停止当前惯性
                renderer.stopInertiaRotation()
                
            case .changed:
                if isPanning {
                    // 使用轨迹球算法计算旋转
                    renderer.applyTrackballRotation(
                        from: lastPanPoint,
                        to: currentPoint,
                        bounds: view.bounds
                    )
                    
                    // 记录速度用于惯性计算
                    let velocity = CGPoint(
                        x: currentPoint.x - lastPanPoint.x,
                        y: currentPoint.y - lastPanPoint.y
                    )
                    
                    panVelocityTracker.append(velocity)
                    panTimeTracker.append(currentTime)
                    
                    // 保持最近的几个样本
                    if panVelocityTracker.count > maxVelocitySamples {
                        panVelocityTracker.removeFirst()
                        panTimeTracker.removeFirst()
                    }
                    
                    lastPanPoint = currentPoint
                }
                
            case .ended, .cancelled:
                isPanning = false
                
                // 计算平均速度并启动惯性
                if panVelocityTracker.count >= 2 {
                    let averageVelocity = calculateAverageVelocity()
                    renderer.startInertiaRotation(velocity: averageVelocity, bounds: view.bounds)
                }
                
                // 清理速度追踪
                panVelocityTracker.removeAll()
                panTimeTracker.removeAll()
                
            default:
                break
            }
        }
        
        private func calculateAverageVelocity() -> CGPoint {
            guard panVelocityTracker.count >= 2, panTimeTracker.count >= 2 else {
                return .zero
            }
            
            // 计算最近几个样本的加权平均速度
            var totalVelocity = CGPoint.zero
            var totalWeight: Double = 0
            
            for i in 0..<panVelocityTracker.count {
                // 越新的样本权重越大
                let weight = Double(i + 1)
                totalVelocity.x += panVelocityTracker[i].x * weight
                totalVelocity.y += panVelocityTracker[i].y * weight
                totalWeight += weight
            }
            
            if totalWeight > 0 {
                return CGPoint(
                    x: totalVelocity.x / totalWeight,
                    y: totalVelocity.y / totalWeight
                )
            }
            
            return .zero
        }
        
        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let renderer = renderer, renderer.gesturesEnabled else { return }
            
            // 缩放时停止惯性旋转
            if gesture.state == .began {
                renderer.stopInertiaRotation()
            }
            
            renderer.scale *= Float(gesture.scale)
            renderer.scale = max(0.5, min(3.0, renderer.scale))
            
            gesture.scale = 1.0
        }
    }
}
