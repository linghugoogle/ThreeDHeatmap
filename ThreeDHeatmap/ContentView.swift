//
//  ContentView.swift
//  ThreeDHeatmap
//
//  Created by linghugoogle on 2025/9/30.
//

import SwiftUI

struct ContentView: View {
    @State private var gesturesEnabled = true
    
    var body: some View {
        NavigationView {
            VStack {
                // 3D 热力图视图
                HeatmapView(gesturesEnabled: $gesturesEnabled)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // 控制面板
                VStack(spacing: 16) {
                    HStack {
                        Text("手势控制")
                            .font(.headline)
                        Spacer()
                        Toggle("", isOn: $gesturesEnabled)
                    }
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("操作说明:")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        
                        HStack {
                            Image(systemName: "hand.draw")
                            Text("拖拽旋转视角")
                        }
                        .font(.caption)
                        
                        HStack {
                            Image(systemName: "magnifyingglass")
                            Text("双指缩放")
                        }
                        .font(.caption)
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
                .padding(.horizontal)
                .padding(.bottom)
            }
            .navigationTitle("3D 热力图")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

#Preview {
    ContentView()
}
