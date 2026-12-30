# Cat Cursor 🐱

把你的桌面鼠标指针，换成一只**圆润绒面、会追着光标跑、会实时互动**的动画小猫。

无需任何系统权限、完全离线运行、零第三方依赖——随时一键开关，退出即恢复系统默认指针。

![Cat Cursor 实时互动演示](docs/demo.gif)

**[下载 macOS 通用版（Cat-Cursor-Mac.zip）](https://github.com/Max-Reisinger/cat-cursor/releases/latest/download/Cat-Cursor-Mac.zip)** · **[下载 Windows 免安装版（Cat-Cursor-Windows.exe）](https://github.com/Max-Reisinger/cat-cursor/releases/latest/download/Cat-Cursor-Windows.exe)** · [查看全部版本](https://github.com/Max-Reisinger/cat-cursor/releases)

---

## 这个项目是什么？

**Cat Cursor** 是一个轻量级开源桌面趣味光标工具，使用原生 GPU 着色器与骨骼动画实时渲染：

- **全新圆润绒面猫科造型**：饱满圆脸与软萌梨形坐姿、解析级平滑外凸叶形猫耳（无分段锯齿）、细腻 3D 绒面体积光影与暖金大眼；v1.6 新增 **东北虎 / 白虎**（额头「王」字、虎耳白斑）与 **草原金狮 / 白狮**（3D 立体花瓣鬃毛、尾尖毛球），各自配有真实动物习性动作与专属音效。
- **高刷流畅、轻量低耗**：macOS 原生 **Swift + Metal** 编写，采用投影包围盒裁剪与距离场优化；Windows 端同步提供原生 **C# + Direct3D/HLSL** 源码。
- **零权限、内置一键更新**：不需要辅助功能或录屏权限，支持打字时自动让到一边、隐藏系统箭头、仅显示点击小圆点、开机自动启动；内置 GitHub Release 新版本自动检测与一键更新。

---

## 项目里有什么？

### 1. 丰富的鼠标实时互动与音效

![鼠标实时互动一览](docs/reactions.png)

你的每一次操作，小猫都会用专属骨骼动画和柔和音效回应：

| 操作 | 小猫反应 |
|---|---|
| **移动鼠标** | 一路小跑/疾跑追随指针方向 |
| **左键 / 右键单击** | 伸出左爪 / 右爪轻轻拍拍 |
| **长按拖拽** | 双爪一起用力拉着文件或窗口 |
| **滚动滚轮** | 团成圆滚滚的毛球翻滚 |
| **轻晃鼠标** | 眯眼呼噜呼噜，头顶冒出小爱心 |
| **用力狂晃** | 转晕摔倒仰面躺平，头顶冒星星 |
| **调节系统音量** | 抬头张嘴“喵！”一声回应 |
| **打开应用** | 乖乖坐着陪你一起加载等待 |
| **静置不动** | 先坐下 → 自动玩耍桌面玩具 → 卷成一团打盹睡觉 |

点击、滚动、呼噜、摔倒与喵叫均配有柔和音效，可在顶部菜单栏一键开关，或在设置中自由调节音量。

### 2. 15 款内置样式（9 款猫咪 + 4 款老虎/狮子 + 2 款线条小狗）

![9 款内置圆润猫咪样式](docs/characters.png)

内置 **7 款日常经典猫咪**、**2 位超能力英雄猫**、**4 款习性大猫（老虎/狮子）**与 **2 款简笔画线条小狗**，开箱即用，也全部支持一键复制并二次定制：

- **经典猫咪**：午夜（Midnight）、橘子酱（Marmalade）、燕尾服（Tuxedo）、三花（Calico）、暹罗（Siamese）、烟灰（Smoke）、圣诞猫（Santa Paws）
- **英雄猫（macOS）**：闪电猫（Voltpaw）、暗影猫（Duskclaw）
- **习性大猫（v1.6 新增）**：
  - **东北虎 / 白虎**：慢移低伏潜行（微眯猎手眼）、左/右键重拍出 3 道虎爪爪痕、调音量伏身仰天虎啸 + 声波、轻晃喷鼻蹭脸（Chuffing）、玩小鱼时拍水花戏水、静置侧躺晾肚皮睡
  - **草原金狮 / 白狮**：昂首威风阔步、左/右键狮王按掌 + 金色震动波纹、调音量鬃毛瞬间炸大 24% 狮吼、停留进入狮身人面像卧姿并定时打哈欠、玩毛线球时追咬自己尾尖毛球、静置下巴枕前爪大睡
- **线条小狗搭档（v1.7 新增）**：
  - **线条小白（马尔济斯）**：纯白简笔平涂、蓬松微卷云朵轮廓、极简黑豆豆眼与 `ω` 微笑、粗黑墨线 + 外层白贴纸边
  - **线条小金毛**：暖奶茶浅棕平涂、光滑圆润垂耳、珊瑚红项圈与摇尾 `//` 动感线
  - 专属习性：小短腿哒哒跑、点击戳戳冒红心、轻晃高举双爪贴贴摇摆、狂晃趴地融化成软团子（`> <` 委屈眼）、闲置拍简笔画小骨头

### 3. 4 种桌面互动玩具 + 随时可扔的毛线球

![4 种自动玩耍桌面玩具](docs/toys.png)

鼠标安静几秒后，小猫会自动掏出玩具自娱自乐，你一移动鼠标或开始打字它就立刻停下回到身边：

- 支持在设置中选择：**毛线球**、**发条老鼠**、**逗猫羽毛**、**毛绒小鱼**、**随机切换**或**关闭**。
- 还可以点击菜单栏中的 **「扔一个毛线球」**，随时在桌面上丢出一个可物理抛掷的毛线球和小猫玩。

### 4. 6 种超能力特效（macOS）

![6 种超能力特效](docs/heroes.png)

快速移动光标或点击鼠标时，英雄猫会释放专属 GPU 粒子特效：**闪电**、**火焰**、**冰霜**、**地震**、**暗影**、**星尘**。除了内置的 Voltpaw 与 Duskclaw，你也可以在自定义面板中为任意猫咪搭配英雄服、头套、披风与超能力颜色。

### 5. 深度自定义工作室

点击菜单栏 **「自定义…」** 即可打开可视化定制窗口（支持 360° 拖动旋转预览、17 个动作一键试看、显示骨骼线，并提供「毛线」与「猫咪部件」两套界面主题）：

- **毛色与花纹**：主色、副色、耳内色，内置 8 种花纹（纯色、虎斑纹、燕尾服、花斑、重点色、斑点、英雄服和面罩、英雄服和头套）
- **五官细节**：眼睛大小、瞳孔大小、瞳色、小鼻子开关
- **体型比例**：自由调节身体胖瘦、头部大小、耳朵长短、尾巴长度与蓬松度
- **配饰与贴纸**：项圈和铃铛、蝴蝶结、圣诞帽、披风；支持自定义贴纸描边粗细/颜色与说话台词，也可点击 **「随机生成」** 发现新造型

### 6. 多语言支持

![多语言切换面板](docs/languages.png)

内置 **简体中文、English、Français、日本語、Español** 5 种语言，默认跟随系统语言自动切换。点击设置窗口顶部的气泡图标即可切换语言，或通过 **「创建语言… / 添加语言…」** 导入你自己的 JSON 语言包（详见 [Languages/README.md](Languages/README.md)）。

---

## 安装与使用

### macOS 安装（推荐）

1. 下载最新安装包：[Cat-Cursor-Mac.zip](https://github.com/Max-Reisinger/cat-cursor/releases/latest/download/Cat-Cursor-Mac.zip)（支持 macOS 14+，Apple Silicon 与 Intel 通用）。
2. 解压后将 **Cat Cursor.app** 拖入「应用程序（Applications）」文件夹并打开。
3. **首次打开提示**：由于本开源项目未经过付费 Apple 开发者账号公证，首次打开若被系统拦截，前往 **系统设置 → 隐私与安全性**，下滑点击 **仍要打开** 即可（只需操作一次）。

### 快捷键与开关

- **macOS**：按 `Control + Option + Command + C` 或点击屏幕顶部菜单栏小猫图标随时开关 / 退出。
- **Windows**：按 `Ctrl + Alt + Shift + C` 或通过系统托盘小猫图标随时开关 / 退出。

---

## 项目结构与本地构建

### macOS（Swift + Metal）

仅需安装 Xcode Command Line Tools，无其他外部依赖：

```bash
# 编译通用版（arm64 + x86_64）、打包 zip 并安装到 ~/Applications
./build.sh

# 仅编译打包到 build/ 目录，不覆盖本机安装
./build.sh --no-install

# 运行无头逻辑测试（不会移动鼠标指针）
CATCURSOR_DIR=$(mktemp -d) "build/Cat Cursor.app/Contents/MacOS/CatCursor" --logictest
```

### Windows（C# + Direct3D / HLSL）

Windows 端源码位于 `windows/` 目录，已同步圆润猫咪模型与着色器，无额外 NuGet 依赖：

```bash
dotnet build windows
```

### 核心模块一览

| 路径 | 职责说明 |
|---|---|
| `Sources/Rig.swift` | 猫咪骨骼结构、圆润比例与平滑坐姿过渡 |
| `Sources/Renderer.swift` | Metal SDF 着色器、解析级叶形耳、3D 绒面光影与包围盒裁剪 |
| `Sources/Pose.swift` | 17 种动作姿态与弹簧动画插值 |
| `Sources/Follower.swift` | 鼠标速度、点击、滚轮、晃动与静置状态机 |
| `Sources/Style.swift` | 内置猫咪样式定义与随机样式生成器 |
| `Sources/Toys.swift` | 4 种桌面玩具动作与绘制 |
| `Sources/Powers.swift` | 6 种超能力粒子物理与 Metal 特效渲染 |
| `Sources/Studio.swift` / `Play.swift` | 自定义设置窗口、两套界面主题与菜单栏交互 |
| `Sources/Updater.swift` | GitHub Release 自动检测更新与一键原地替换升级 |
| `Sources/Lang.swift` / `Languages/` | 多语言加载与 5 套内置语言包 |
| `windows/` | Windows 10/11 原生 C# 与 HLSL 实现 |
| `Sounds/` | 内置猫叫与交互音效资源 |

---

## 致谢

本项目基于 [brocketdesign/cat-cursor](https://github.com/brocketdesign/cat-cursor) 进行圆润猫咪模型重构、着色器性能优化与功能定制；最初创意灵感源自 [bitan paul (@bitan_builds)](https://x.com/bitan_builds/status/2136065279038029899)。
