# 📅 时光课代表

一款基于 Flutter 开发的优雅、跨平台的课程表管理应用。支持周/日视图切换、灵活的时间设置、课程导入导出、多主题配色等丰富功能，让你的学习日程井井有条。

![Flutter](https://img.shields.io/badge/Flutter-3.16+-blue.svg)
![Dart](https://img.shields.io/badge/Dart-3.2+-blue.svg)
![License](https://img.shields.io/badge/License-MIT-green.svg)

## ✨ 功能特性

- **双视图切换**：周视图 / 日视图，直观查看课程安排
- **灵活的课程管理**：增删改查、周次选择（支持滑动批量选择）、时间冲突检测
- **自定义时间表**：可分别设置上午/下午/晚上的节次数、每节课时长、课间休息时长，并自动计算后续时间
- **主题定制**：亮色/暗色/跟随系统，多种主题色，课程块圆角开关
- **数据导入导出**：支持 JSON / CSV 格式，自动识别 UTF-8 / GBK 编码，内置导入模板
- **开学周次自动计算**：设置开学日期后，自动定位当前教学周
- **本地数据存储**：使用 Hive 数据库，无需网络，隐私安全

## 📱 平台支持

- Android
- iOS
- Web
- Windows / macOS / Linux（桌面端支持文件导入导出）

## 🛠️ 技术栈

- **Flutter** (Material 3 设计)
- **Dart**
- **Hive** (本地持久化)
- **Provider** (状态管理)
- **file_picker** (文件选择)
- **flutter_localizations** (中文支持)

## 🚀 快速开始

### 环境要求

- Flutter SDK >= 3.16.0
- Dart SDK >= 3.2.0

### 安装步骤

1. 克隆仓库
```bash
git clone https://gitee.com/hhhh_hhhh/class_schedule.git
cd class_schedule
```

2. 获取依赖
```bash
flutter pub get
```

3. 运行应用
```bash
flutter run
```

### 构建安装包

- Android APK：`flutter build apk`
- iOS：`flutter build ios`
- Web：`flutter build web`

## 📖 使用指南

### 添加课程
- 在周视图中点击空白格子 → 填写课程信息 → 选择周次（支持滑动多选）
- 或在日视图中点击右上角“+”按钮

### 导入课程
1. 点击导入按钮
2. 选择 JSON 或 CSV 文件（可下载模板）
3. 系统自动检测编码并去重导入

### 时间设置
进入“设置 → 时间设置”：
- 调整上午/下午/晚上的节次数
- 修改每节课时长和课间休息
- 单击单个节次可分别调整起止时间

### 样式自定义
进入“样式”页面：
- 切换浅色/深色/跟随系统主题
- 选择主题色
- 开启/关闭课程块圆角

## 📁 项目结构

```
lib/
└── main.dart                 # 应用入口，状态管理，数据模型，数据库
```

## 📄 开源许可

本项目采用 [MIT 许可证](LICENSE)。  
你可以自由使用、修改、分发本项目，但需保留原始版权声明。

---

