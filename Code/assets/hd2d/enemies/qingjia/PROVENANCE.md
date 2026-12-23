# 青甲龟实时骨骼 · 原创资产

本模型由项目内 `Code/tools/build_qingjia_rig.py` 用 Blender 4.3.2 生成。曲面盾片、角质边缘、头颈、四肢、尾、色板及 7 段动作均为本次编写的程序化几何与关键帧，不取自第三方模型、贴图或动作，不下载外部资源。

源坐标 +Y 向前、Z 向上；GLTF 导入 Godot 为 -Z 向前、Y 向上。一个蒙皮网格（13 骨、14 材质区、2431 个 Blender 源顶点），动作 idle / walk / charge / windup / attack / hurt / die。glTF 已验证含 JOINTS_0、WEIGHTS_0、7 个动画及 13 个 joints。原生 Godot 4.7 Compatibility 96×96 取 7 动作 × 8 方位 × 4 相位的 224 张图形采样，非空且未裁边。独立模型预览不能代替游戏集成、手机性能或完整 HD-2D 验收。

重生成（Blender，输出目录替换成相应路径）：

    blender -b --factory-startup -t 2 -P Code/tools/build_qingjia_rig.py -- /absolute/output

脚本会生成可编辑的 .blend 及运行用 .glb。仓库跟踪生成脚本和实际使用的 GLB，避免重复存储 Blender 工程。
