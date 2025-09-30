# 3D 热力图可视化

一个使用 SwiftUI 和 Metal 构建的精美 3D 热力图可视化应用，专为在交互式 3D 环境中显示 GitHub 风格的贡献数据而设计。

## 功能特性

- **3D 交互式可视化**：通过直观的手势控制浏览数据
- **轨迹球旋转**：具有惯性物理效果的平滑旋转，提供自然的交互体验
- **双指缩放**：缩放可视化以聚焦特定区域
- **月份标签**：清晰的时间指示器，便于理解数据
- **高性能渲染**：利用 Metal 实现流畅的 60fps 渲染
- **现代化界面**：简洁的 SwiftUI 界面，带有手势控制开关

## 截图展示

![3D 热力图演示](Preview/demo.jpg)

## 技术亮点

- **Metal 渲染**：自定义 Metal 着色器实现高性能 3D 图形
- **轨迹球算法**：将 2D 触摸手势直观地映射为 3D 旋转
- **惯性物理**：基于动量的自然旋转，具有可配置的衰减效果
- **基于纹理的标签**：使用 Metal 纹理高效渲染文本
- **多重采样**：4x MSAA 实现平滑的抗锯齿图形

## 系统要求

- iOS 14.0+
- Xcode 12.0+
- Swift 5.0+
- 支持 Metal 的设备

## 安装说明

1. 克隆仓库：

```bash
git clone https://github.com/linghugoogle/ThreeDHeatmap.git
```

2. 在 Xcode 中打开 `ThreeDHeatmap.xcodeproj`
3. 在设备或模拟器上构建并运行项目

## 使用方法

### 基本控制

- **拖拽**：围绕中心旋转 3D 热力图
- **双指缩放**：放大/缩小可视化
- **开关切换**：使用手势控制开关启用/禁用交互

### 数据结构

热力图显示一个 52×7 的网格，表示：

- **周数**：一年中的 52 周（X 轴）
- **天数**：一周中的 7 天（Y 轴）
- **强度**：高度和颜色表示数据值（Z 轴）

## 架构设计

### 核心组件

- **MetalRenderer**：处理 3D 图形的主要渲染引擎
- **HeatmapView**：Metal 视图的 SwiftUI 包装器，处理手势
- **Shaders.metal**：用于顶点和片段处理的自定义 Metal 着色器
- **ContentView**：带有控件和布局的主界面

### 关键算法

- **轨迹球映射**：将 2D 屏幕坐标转换为 3D 旋转向量
- **矩阵变换**：3D 渲染的模型-视图-投影管道
- **惯性系统**：基于物理的动量系统，提供自然的交互感受

## 自定义配置

### 修改数据

编辑 `MetalRenderer.swift` 中的 `generateHeatmapData()` 方法：

```swift
private func generateHeatmapData() {
    // 在这里自定义你的数据生成逻辑
    for week in 0..<52 {
        var weekData: [Float] = []
        for day in 0..<7 {
            let intensity = Float.random(in: 0...1)
            weekData.append(intensity)
        }
        heatmapData.append(weekData)
    }
}
```

### 调整颜色

修改 `colorForIntensity()` 方法来改变配色方案：

```swift
private func colorForIntensity(_ intensity: Float) -> simd_float4 {
    // 在这里自定义你的颜色映射
    return simd_float4(intensity, 0.5, 1.0 - intensity, 1.0)
}
```

## 贡献指南

1. Fork 本仓库
2. 创建你的功能分支 (`git checkout -b feature/AmazingFeature`)
3. 提交你的更改 (`git commit -m 'Add some AmazingFeature'`)
4. 推送到分支 (`git push origin feature/AmazingFeature`)
5. 打开一个 Pull Request

## 许可证

本项目采用 MIT 许可证 - 查看 [LICENSE](LICENSE) 文件了解详情。

## 致谢

- 灵感来源于 GitHub 的贡献图表
- 使用 Apple 的 Metal 框架构建
- 采用 SwiftUI 进行现代 iOS 开发

## 联系方式

- GitHub: [@linghugoogle](https://github.com/linghugoogle)
- 邮箱: linghugoogle@163.com

---

**注意**：本项目展示了高级 iOS 开发技术，包括 Metal 渲染、3D 数学和手势处理。它是学习 iOS 高性能图形编程的完美项目。
