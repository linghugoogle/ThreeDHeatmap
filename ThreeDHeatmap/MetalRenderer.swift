//
//  MetalRenderer.swift
//  ThreeDHeatmap
//
//  Created by linghugoogle on 2025/9/30.
//

import Metal
import MetalKit
import simd

class MetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var textPipelineState: MTLRenderPipelineState?
    private var depthState: MTLDepthStencilState?
    private var vertexBuffer: MTLBuffer?
    private var indexBuffer: MTLBuffer?
    private var uniformBuffer: MTLBuffer?
    private var textVertexBuffer: MTLBuffer?
    private var textIndexBuffer: MTLBuffer?
    private var textTexture: MTLTexture?  // 新增：文本纹理
    
    // 3D 变换矩阵
    private var modelMatrix = matrix_identity_float4x4
    private var viewMatrix = matrix_identity_float4x4
    private var projectionMatrix = matrix_identity_float4x4
    
    // 轨迹球旋转
    private var rotationMatrix = matrix_identity_float4x4
    var scale: Float = 1.0
    var gesturesEnabled = true
    
    // 惯性旋转相关
    private var angularVelocity: simd_float3 = simd_float3(0, 0, 0)
    private var lastRotationAxis: simd_float3 = simd_float3(0, 0, 0)
    private var lastRotationAngle: Float = 0
    private var isInertiaActive = false
    private var inertiaDecayRate: Float = 0.95 // 惯性衰减率
    private var minInertiaThreshold: Float = 0.001 // 最小惯性阈值
    
    // 时间追踪
    private var lastUpdateTime: CFTimeInterval = 0
    
    // 热力图数据 (52周 x 7天)
    private var heatmapData: [[Float]] = []
    
    // 月份标识相关
    private let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                              "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    
    struct Vertex {
        let position: simd_float3
        let color: simd_float4
        let normal: simd_float3
    }
    
    // 修改：文本顶点结构，添加纹理坐标
    struct TextVertex {
        let position: simd_float3
        let texCoord: simd_float2
    }
    
    struct Uniforms {
        var modelViewProjectionMatrix: simd_float4x4
        var modelMatrix: simd_float4x4
        var normalMatrix: simd_float4x4
        var cameraPosition: simd_float3
    }
    
    init?(device: MTLDevice) {
        self.device = device
        guard let commandQueue = device.makeCommandQueue() else { return nil }
        self.commandQueue = commandQueue
        
        super.init()
        
        generateHeatmapData()
        setupPipeline()
        createTextTexture()    // 新增：创建文本纹理
        setupTextPipeline()
        setupBuffers()
        setupTextBuffers()
        setupDepthState()
        startInertiaUpdates()
    }
    
    // 启动惯性更新定时器
    private func startInertiaUpdates() {
        let displayLink = CADisplayLink(target: self, selector: #selector(updateInertia))
        displayLink.add(to: .main, forMode: .common)
    }
    
    // 惯性更新
    @objc private func updateInertia() {
        let currentTime = CACurrentMediaTime()
        
        if lastUpdateTime == 0 {
            lastUpdateTime = currentTime
            return
        }
        
        let deltaTime = Float(currentTime - lastUpdateTime)
        lastUpdateTime = currentTime
        
        if isInertiaActive && length(angularVelocity) > minInertiaThreshold {
            // 应用惯性旋转
            let rotationAngle = length(angularVelocity) * deltaTime
            let rotationAxis = normalize(angularVelocity)
            
            let inertiaRotation = matrix_float4x4_rotation(radians: rotationAngle, axis: rotationAxis)
            rotationMatrix = matrix_multiply(inertiaRotation, rotationMatrix)
            
            // 应用衰减
            angularVelocity *= inertiaDecayRate
        } else {
            isInertiaActive = false
            angularVelocity = simd_float3(0, 0, 0)
        }
    }
    
    // 轨迹球算法：将屏幕坐标映射到球面
    func trackballMapping(point: CGPoint, bounds: CGRect) -> simd_float3 {
        // 将屏幕坐标转换到 [-1, 1] 范围
        let x = Float((2.0 * point.x - bounds.width) / bounds.width)
        let y = Float((bounds.height - 2.0 * point.y) / bounds.height)
        
        let length = x * x + y * y
        let trackballRadius: Float = 0.8 // 轨迹球半径
        
        var z: Float
        
        if length <= trackballRadius * trackballRadius {
            // 在球面内部
            z = sqrt(trackballRadius * trackballRadius - length)
        } else {
            // 在球面外部，投影到球面边缘
            z = trackballRadius * trackballRadius / (2.0 * sqrt(length))
        }
        
        return normalize(simd_float3(x, y, z))
    }
    
    // 应用轨迹球旋转
    func applyTrackballRotation(from startPoint: CGPoint, to endPoint: CGPoint, bounds: CGRect) {
        let startVector = trackballMapping(point: startPoint, bounds: bounds)
        let endVector = trackballMapping(point: endPoint, bounds: bounds)
        
        // 计算旋转轴和角度
        let rotationAxis = cross(startVector, endVector)
        let axisLength = length(rotationAxis)
        
        // 如果旋转轴长度很小，忽略
        if axisLength < 0.001 {
            return
        }
        
        // 归一化旋转轴
        let normalizedAxis = rotationAxis / axisLength
        
        // 计算旋转角度
        let dotProduct = dot(startVector, endVector)
        let rotationAngle = atan2(axisLength, dotProduct)
        
        // 限制旋转速度
        let maxRotationSpeed: Float = 0.2
        let clampedAngle = max(-maxRotationSpeed, min(maxRotationSpeed, rotationAngle))
        
        // 创建旋转矩阵
        let rotationMatrix = matrix_float4x4_rotation(radians: clampedAngle, axis: normalizedAxis)
        
        // 应用旋转
        self.rotationMatrix = matrix_multiply(rotationMatrix, self.rotationMatrix)
        
        // 更新角速度用于惯性
        lastRotationAxis = normalizedAxis
        lastRotationAngle = clampedAngle
        
        // 停止当前惯性
        isInertiaActive = false
    }
    
    // 开始惯性旋转
    func startInertiaRotation(velocity: CGPoint, bounds: CGRect) {
        // 将速度转换为角速度
        let velocityScale: Float = 0.05
        let angularSpeed = Float(sqrt(velocity.x * velocity.x + velocity.y * velocity.y)) * velocityScale
        
        if angularSpeed > minInertiaThreshold && length(lastRotationAxis) > 0 {
            angularVelocity = lastRotationAxis * angularSpeed * 10 // 放大惯性效果
            isInertiaActive = true
        }
    }
    
    // 停止惯性旋转
    func stopInertiaRotation() {
        isInertiaActive = false
        angularVelocity = simd_float3(0, 0, 0)
    }
    
    private func generateHeatmapData() {
        // 生成模拟的热力图数据 (52周 x 7天)
        heatmapData = Array(0..<52).map { week in
            Array(0..<7).map { day in
                // 模拟不同的活动强度
                let baseValue = sin(Float(week) * 0.1) * cos(Float(day) * 0.3)
                let randomFactor = Float.random(in: 0...1)
                return max(0, baseValue + randomFactor * 0.5)
            }
        }
    }
    
    private func setupPipeline() {
        guard let library = device.makeDefaultLibrary() else { return }
        
        let vertexFunction = library.makeFunction(name: "vertex_main")
        let fragmentFunction = library.makeFunction(name: "fragment_main")
        
        // 创建顶点描述符
        let vertexDescriptor = MTLVertexDescriptor()
        
        // 位置属性 (attribute 0)
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        
        // 颜色属性 (attribute 1)
        vertexDescriptor.attributes[1].format = .float4
        vertexDescriptor.attributes[1].offset = MemoryLayout<simd_float3>.stride
        vertexDescriptor.attributes[1].bufferIndex = 0
        
        // 法线属性 (attribute 2)
        vertexDescriptor.attributes[2].format = .float3
        vertexDescriptor.attributes[2].offset = MemoryLayout<simd_float3>.stride + MemoryLayout<simd_float4>.stride
        vertexDescriptor.attributes[2].bufferIndex = 0
        
        // 顶点缓冲区布局
        vertexDescriptor.layouts[0].stride = MemoryLayout<Vertex>.stride
        vertexDescriptor.layouts[0].stepRate = 1
        vertexDescriptor.layouts[0].stepFunction = .perVertex
        
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.depthAttachmentPixelFormat = .depth32Float
        
        // 启用多重采样抗锯齿
        pipelineDescriptor.sampleCount = 4
        
        do {
            pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            print("Failed to create pipeline state: \(error)")
        }
    }
    
    private func setupBuffers() {
        var vertices: [Vertex] = []
        var indices: [UInt16] = []
        
        let cubeSize: Float = 0.06
        let spacing: Float = 0.08
        
        // 计算模型的几何中心偏移
        let totalWidth = Float(52 - 1) * spacing  // 52周
        let totalDepth = Float(7 - 1) * spacing   // 7天
        let centerOffsetX = -totalWidth / 2
        let centerOffsetZ = -totalDepth / 2
        let centerOffsetY = -0.125  // 调整Y轴中心，考虑立方体的平均高度
        
        for week in 0..<52 {
            for day in 0..<7 {
                let intensity = heatmapData[week][day]
                let height = intensity * 0.25 + 0.01 // 调整高度比例
                
                // 应用中心偏移，使模型几何中心位于原点
                let x = centerOffsetX + Float(week) * spacing
                let z = centerOffsetZ + Float(day) * spacing
                let y = centerOffsetY
                
                // 根据强度计算颜色 - 更精细的渐变
                let color = colorForIntensity(intensity)
                
                // 创建立方体的8个顶点，添加法线
                let baseIndex = UInt16(vertices.count)
                
                // 底面4个顶点 (法线向下)
                let bottomNormal = simd_float3(0, -1, 0)
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z - cubeSize/2), color: color, normal: bottomNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z - cubeSize/2), color: color, normal: bottomNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z + cubeSize/2), color: color, normal: bottomNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z + cubeSize/2), color: color, normal: bottomNormal))
                
                // 顶面4个顶点 (法线向上)
                let topNormal = simd_float3(0, 1, 0)
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z - cubeSize/2), color: color, normal: topNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z - cubeSize/2), color: color, normal: topNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z + cubeSize/2), color: color, normal: topNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z + cubeSize/2), color: color, normal: topNormal))
                
                // 侧面顶点 (为每个面添加正确的法线)
                // 前面 (z-)
                let frontNormal = simd_float3(0, 0, -1)
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z - cubeSize/2), color: color, normal: frontNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z - cubeSize/2), color: color, normal: frontNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z - cubeSize/2), color: color, normal: frontNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z - cubeSize/2), color: color, normal: frontNormal))
                
                // 后面 (z+)
                let backNormal = simd_float3(0, 0, 1)
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z + cubeSize/2), color: color, normal: backNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z + cubeSize/2), color: color, normal: backNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z + cubeSize/2), color: color, normal: backNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z + cubeSize/2), color: color, normal: backNormal))
                
                // 左面 (x-)
                let leftNormal = simd_float3(-1, 0, 0)
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z + cubeSize/2), color: color, normal: leftNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, 0, z - cubeSize/2), color: color, normal: leftNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z - cubeSize/2), color: color, normal: leftNormal))
                vertices.append(Vertex(position: simd_float3(x - cubeSize/2, height, z + cubeSize/2), color: color, normal: leftNormal))
                
                // 右面 (x+)
                let rightNormal = simd_float3(1, 0, 0)
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z - cubeSize/2), color: color, normal: rightNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, 0, z + cubeSize/2), color: color, normal: rightNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z + cubeSize/2), color: color, normal: rightNormal))
                vertices.append(Vertex(position: simd_float3(x + cubeSize/2, height, z - cubeSize/2), color: color, normal: rightNormal))
                
                // 立方体的索引 (6个面，每面2个三角形)
                let faceIndices: [[UInt16]] = [
                    // 底面
                    [0, 2, 1, 0, 3, 2],
                    // 顶面
                    [4, 5, 6, 4, 6, 7],
                    // 前面
                    [8, 9, 10, 8, 10, 11],
                    // 后面
                    [12, 13, 14, 12, 14, 15],
                    // 左面
                    [16, 17, 18, 16, 18, 19],
                    // 右面
                    [20, 21, 22, 20, 22, 23]
                ]
                
                for face in faceIndices {
                    for index in face {
                        indices.append(baseIndex + index)
                    }
                }
            }
        }
        
        vertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<Vertex>.stride, options: [])
        indexBuffer = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt16>.stride, options: [])
        uniformBuffer = device.makeBuffer(length: MemoryLayout<Uniforms>.stride, options: [])
    }
    
    private func colorForIntensity(_ intensity: Float) -> simd_float4 {
        // 更精细的 GitHub 风格绿色渐变
        if intensity < 0.05 {
            return simd_float4(0.95, 0.95, 0.95, 1.0) // 几乎白色
        } else if intensity < 0.2 {
            return simd_float4(0.76, 0.93, 0.76, 1.0) // 很浅的绿色
        } else if intensity < 0.4 {
            return simd_float4(0.48, 0.82, 0.48, 1.0) // 浅绿色
        } else if intensity < 0.6 {
            return simd_float4(0.25, 0.68, 0.25, 1.0) // 中等绿色
        } else if intensity < 0.8 {
            return simd_float4(0.13, 0.54, 0.13, 1.0) // 深绿色
        } else {
            return simd_float4(0.05, 0.35, 0.05, 1.0) // 最深绿色
        }
    }
    
    private func updateMatrices(size: CGSize) {
        // 计算模型的几何中心
        let spacing: Float = 0.08
        let modelCenterX: Float = 0  // 已经通过 startX 居中
        let modelCenterY: Float = 0.125  // 大约是平均高度的一半
        let modelCenterZ: Float = 0  // 已经通过 startZ 居中
        
        // 创建平移矩阵，将模型中心移到原点
        let centerTranslation = matrix_float4x4(
            simd_float4(1, 0, 0, -modelCenterX),
            simd_float4(0, 1, 0, -modelCenterY),
            simd_float4(0, 0, 1, -modelCenterZ),
            simd_float4(0, 0, 0, 1)
        )
        
        // 创建逆平移矩阵，将模型移回原位置
        let inverseCenterTranslation = matrix_float4x4(
            simd_float4(1, 0, 0, modelCenterX),
            simd_float4(0, 1, 0, modelCenterY),
            simd_float4(0, 0, 1, modelCenterZ),
            simd_float4(0, 0, 0, 1)
        )
        
        // 模型矩阵 - 先移到原点，应用旋转和缩放，再移回
        let scaleMatrix = matrix_float4x4_scale(scale, scale, scale)
        let rotationAndScale = matrix_multiply(rotationMatrix, scaleMatrix)
        let centeredTransform = matrix_multiply(centerTranslation, rotationAndScale)
        modelMatrix = matrix_multiply(inverseCenterTranslation, centeredTransform)
        
        // 视图矩阵 - 调整相机位置以更好地观察模型
        let eye = simd_float3(0, 2, 5)
        let center = simd_float3(modelCenterX, modelCenterY, modelCenterZ)
        let up = simd_float3(0, 1, 0)
        viewMatrix = matrix_float4x4_look_at(eye: eye, center: center, up: up)
        
        // 投影矩阵
        let aspect = Float(size.width / size.height)
        projectionMatrix = matrix_float4x4_perspective(fovyRadians: Float.pi / 4, aspect: aspect, nearZ: 0.1, farZ: 100)
    }
    
    private func setupDepthState() {
        let depthStateDescriptor = MTLDepthStencilDescriptor()
        depthStateDescriptor.depthCompareFunction = .less
        depthStateDescriptor.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: depthStateDescriptor)
    }
    
    // 新增：创建文本纹理
    private func createTextTexture() {
        let textureWidth = 1024
        let textureHeight = 64
        
        // 创建位图上下文
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * textureWidth
        let bitsPerComponent = 8
        
        guard let context = CGContext(
            data: nil,
            width: textureWidth,
            height: textureHeight,
            bitsPerComponent: bitsPerComponent,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            print("Failed to create CGContext")
            return
        }
        
        // 清除背景为透明
        context.clear(CGRect(x: 0, y: 0, width: textureWidth, height: textureHeight))
        
        // 设置文字绘制参数
        context.setFillColor(UIColor.white.cgColor)
        context.textMatrix = CGAffineTransform.identity
        
        // 创建字体和属性
        let font = CTFontCreateWithName("Helvetica" as CFString, 20, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white
        ]
        
        // 绘制每个月份
        let monthWidth = CGFloat(textureWidth) / 12.0
        for (index, monthName) in monthNames.enumerated() {
            let attributedString = NSAttributedString(string: monthName, attributes: attributes)
            let line = CTLineCreateWithAttributedString(attributedString)
            
            // 计算文字位置
            let bounds = CTLineGetBoundsWithOptions(line, [])
            let x = CGFloat(index) * monthWidth + (monthWidth - bounds.width) / 2
            let y = (CGFloat(textureHeight) - bounds.height) / 2
            
            // 设置文字位置并绘制
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, context)
        }
        
        // 创建CGImage
        guard let cgImage = context.makeImage() else {
            print("Failed to create CGImage from context")
            return
        }
        
        // 直接从像素数据创建Metal纹理
        guard let data = context.data else {
            print("Failed to get pixel data from context")
            return
        }
        
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: textureWidth,
            height: textureHeight,
            mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead]
        
        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            print("Failed to create Metal texture")
            return
        }
        
        // 将像素数据复制到纹理
        let region = MTLRegionMake2D(0, 0, textureWidth, textureHeight)
        texture.replace(region: region, mipmapLevel: 0, withBytes: data, bytesPerRow: bytesPerRow)
        
        self.textTexture = texture
        print("Text texture created successfully")
    }
    
    // 修改：设置文本渲染管道
    private func setupTextPipeline() {
        guard let library = device.makeDefaultLibrary() else { return }
        
        let vertexFunction = library.makeFunction(name: "text_vertex_main")
        let fragmentFunction = library.makeFunction(name: "text_fragment_main")
        
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.depthAttachmentPixelFormat = .depth32Float
        pipelineDescriptor.sampleCount = 4
        
        // 启用混合以支持文本透明度
        pipelineDescriptor.colorAttachments[0].isBlendingEnabled = true
        pipelineDescriptor.colorAttachments[0].rgbBlendOperation = .add
        pipelineDescriptor.colorAttachments[0].alphaBlendOperation = .add
        pipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        pipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
        pipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        pipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        
        // 设置顶点描述符
        let vertexDescriptor = MTLVertexDescriptor()
        // 位置属性
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        
        // 纹理坐标属性
        vertexDescriptor.attributes[1].format = .float2
        vertexDescriptor.attributes[1].offset = MemoryLayout<simd_float3>.stride
        vertexDescriptor.attributes[1].bufferIndex = 0
        
        vertexDescriptor.layouts[0].stride = MemoryLayout<TextVertex>.stride
        vertexDescriptor.layouts[0].stepRate = 1
        vertexDescriptor.layouts[0].stepFunction = .perVertex
        
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        
        do {
            textPipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            print("Failed to create text pipeline state: \(error)")
        }
    }
    
    // 修改：设置文本缓冲区
    private func setupTextBuffers() {
        let spacing: Float = 0.08
        let totalWidth = Float(52 - 1) * spacing
        let centerOffsetX = -totalWidth / 2
        let textY: Float = -0.4  // 文本位置在热力图下方
        let textWidth: Float = totalWidth
        let textHeight: Float = 0.1
        
        // 创建一个矩形来显示文本纹理
        let textVertices: [TextVertex] = [
            // 左下角
            TextVertex(position: simd_float3(centerOffsetX, textY, 0), texCoord: simd_float2(0, 1)),
            // 右下角
            TextVertex(position: simd_float3(centerOffsetX + textWidth, textY, 0), texCoord: simd_float2(1, 1)),
            // 右上角
            TextVertex(position: simd_float3(centerOffsetX + textWidth, textY + textHeight, 0), texCoord: simd_float2(1, 0)),
            // 左上角
            TextVertex(position: simd_float3(centerOffsetX, textY + textHeight, 0), texCoord: simd_float2(0, 0))
        ]
        
        let textIndices: [UInt16] = [
            0, 1, 2,  // 第一个三角形
            0, 2, 3   // 第二个三角形
        ]
        
        textVertexBuffer = device.makeBuffer(bytes: textVertices, length: textVertices.count * MemoryLayout<TextVertex>.stride, options: [])
        textIndexBuffer = device.makeBuffer(bytes: textIndices, length: textIndices.count * MemoryLayout<UInt16>.stride, options: [])
    }
    
    // MARK: - MTKViewDelegate
    
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        updateMatrices(size: size)
    }
    
    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let pipelineState = pipelineState,
              let textPipelineState = textPipelineState,
              let vertexBuffer = vertexBuffer,
              let indexBuffer = indexBuffer,
              let uniformBuffer = uniformBuffer else { return }
        
        updateMatrices(size: view.drawableSize)
        
        // 更新uniform缓冲区
        let uniforms = Uniforms(
            modelViewProjectionMatrix: matrix_multiply(projectionMatrix, matrix_multiply(viewMatrix, modelMatrix)),
            modelMatrix: modelMatrix,
            normalMatrix: modelMatrix.inverse.transpose,
            cameraPosition: simd_float3(0, 2, 5)
        )
        
        let uniformPointer = uniformBuffer.contents().bindMemory(to: Uniforms.self, capacity: 1)
        uniformPointer.pointee = uniforms
        
        let commandBuffer = commandQueue.makeCommandBuffer()!
        let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor)!
        
        // 绘制3D热力图
        renderEncoder.setRenderPipelineState(pipelineState)
        renderEncoder.setDepthStencilState(depthState)
        renderEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        renderEncoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        renderEncoder.drawIndexedPrimitives(type: .triangle, indexCount: indexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0)
        
        // 绘制月份标识（使用纹理）
        if let textVertexBuffer = textVertexBuffer,
           let textIndexBuffer = textIndexBuffer,
           let textTexture = textTexture {
            renderEncoder.setRenderPipelineState(textPipelineState)
            renderEncoder.setVertexBuffer(textVertexBuffer, offset: 0, index: 0)
            renderEncoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
            renderEncoder.setFragmentTexture(textTexture, index: 0)
            
            // 创建采样器
            let samplerDescriptor = MTLSamplerDescriptor()
            samplerDescriptor.minFilter = .linear
            samplerDescriptor.magFilter = .linear
            samplerDescriptor.mipFilter = .linear
            samplerDescriptor.sAddressMode = .clampToEdge
            samplerDescriptor.tAddressMode = .clampToEdge
            let sampler = device.makeSamplerState(descriptor: samplerDescriptor)
            renderEncoder.setFragmentSamplerState(sampler, index: 0)
            
            renderEncoder.drawIndexedPrimitives(type: .triangle, indexCount: textIndexBuffer.length / MemoryLayout<UInt16>.stride, indexType: .uint16, indexBuffer: textIndexBuffer, indexBufferOffset: 0)
        }
        
        renderEncoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

// MARK: - Matrix Helper Functions

extension matrix_float4x4 {
    var inverse: matrix_float4x4 {
        return simd_inverse(self)
    }
    
    var transpose: matrix_float4x4 {
        return simd_transpose(self)
    }
}

func matrix_float4x4_rotation(radians: Float, axis: simd_float3) -> matrix_float4x4 {
    let unitAxis = normalize(axis)
    let ct = cosf(radians)
    let st = sinf(radians)
    let ci = 1 - ct
    let x = unitAxis.x, y = unitAxis.y, z = unitAxis.z
    
    return matrix_float4x4(columns:(
        simd_float4(    ct + x * x * ci, y * x * ci + z * st, z * x * ci - y * st, 0),
        simd_float4(x * y * ci - z * st,     ct + y * y * ci, z * y * ci + x * st, 0),
        simd_float4(x * z * ci + y * st, y * z * ci - x * st,     ct + z * z * ci, 0),
        simd_float4(                  0,                   0,                   0, 1)
    ))
}

func matrix_float4x4_scale(_ sx: Float, _ sy: Float, _ sz: Float) -> matrix_float4x4 {
    return matrix_float4x4(columns:(
        simd_float4(sx,  0,  0, 0),
        simd_float4( 0, sy,  0, 0),
        simd_float4( 0,  0, sz, 0),
        simd_float4( 0,  0,  0, 1)
    ))
}

func matrix_float4x4_look_at(eye: simd_float3, center: simd_float3, up: simd_float3) -> matrix_float4x4 {
    let z = normalize(eye - center)
    let x = normalize(cross(up, z))
    let y = cross(z, x)
    
    return matrix_float4x4(columns:(
        simd_float4(x.x, y.x, z.x, 0),
        simd_float4(x.y, y.y, z.y, 0),
        simd_float4(x.z, y.z, z.z, 0),
        simd_float4(-dot(x, eye), -dot(y, eye), -dot(z, eye), 1)
    ))
}

func matrix_float4x4_perspective(fovyRadians: Float, aspect: Float, nearZ: Float, farZ: Float) -> matrix_float4x4 {
    let ys = 1 / tanf(fovyRadians * 0.5)
    let xs = ys / aspect
    let zs = farZ / (nearZ - farZ)
    
    return matrix_float4x4(columns:(
        simd_float4(xs,  0, 0,   0),
        simd_float4( 0, ys, 0,   0),
        simd_float4( 0,  0, zs, -1),
        simd_float4( 0,  0, zs * nearZ, 0)
    ))
}
