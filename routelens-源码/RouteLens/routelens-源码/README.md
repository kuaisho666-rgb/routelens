# RouteLens · 路线比价

一个自己用的 iOS 小工具：**把高德 App 不摆出来的那条更便宜的路算出来，再告诉你怎么在 App 里钉住它。**

不是导航 App —— 导航还是走高德。它只干一件事：把高德 Web 服务返回的备选路线全枚举出来，摊成一张表，让你看见那条被筛掉的。

## 为什么需要它

高德 App 的备选路线按「几何差异最大化」筛：从候选里挑彼此最不像的两条，相似度高的被淘汰。**便宜的方案常常不在 App 里，不是因为它贵，是因为它长得太像首推。**

实测同一条 600 km 跨省：首推 606.6 km / 342 元，枚举出的备选 606.9 km / 239 元。里程几乎一样，多花 103 元只买到「推荐」两个字。

## 它做什么

| 功能 | 说明 |
|:--|:--|
| 起点精确化 | `level=道路` 时自动补 POI 搜索，避免只定位到路中线 |
| 多策略枚举 | strategy 跑 32 / 1 / 35 / 36，`paths` 全遍历，不取第一条就完事 |
| 比价表 | 里程 / 耗时 / 过路费 / 收费里程 / 费率，标出最便宜和最快 |
| 费用自校验 | 逐段 `tolls` 累加对总数，差值 >2 元标红（返回被截断） |
| 桥隧预警 | 费率 >0.6 元/km 标出来 —— 省钱空间就在那一段 |
| 途经点候选 | 沿目标方案折线搜服务区，筛「距主线 <2km」，点一下用 waypoints 实测复现 |
| 沿线天气 | 高德（相态）+ Open-Meteo（逐小时/降水）双源，冲突标 CONFLICT 取保守 |
| 跳转高德 | `iosamap://path` 把起终点送进 App |

## 需要什么

**一个高德 Web 服务 Key**（免费）。

1. [lbs.amap.com](https://lbs.amap.com) 注册，完成个人实名认证
2. 控制台 → 应用管理 → 创建应用 → 添加 Key
3. **服务平台必须选「Web 服务」** ← 选错就报 `INVALID_USER_KEY` 或 `USERKEY_PLAT_NOMATCH`
4. 把 Key 填进 App 的「设置」页

额度（个人 Key 实测）：驾车路径规划不限量；地理编码 15 万/月；**天气预报 5000/月**。所以路线可以放开枚举，天气要算着用。

## 怎么编出 ipa

Windows 上编不了 iOS —— SwiftUI 要 Xcode，Xcode 只跑 macOS。两条路，用同一套源码。

### 路 A：有 Mac

```bash
brew install xcodegen
xcodegen generate
open RouteLens.xcodeproj      # 选自己的设备，直接 Run
```

### 路 B：没有 Mac —— GitHub Actions 云编译

把整个目录推到自己的 GitHub 仓库（public 即可，Actions 免费），push 后自动跑 `.github/workflows/build.yml`：

1. 打开仓库 → Actions → `build-unsigned-ipa` → 跑完
2. 页面底部 Artifacts 下载 `RouteLens-ipa`
3. 解压得到 `RouteLens.ipa`
4. 丢进全能签签名 → 安装

工作流做的事：装 XcodeGen → 生成工程 → `xcodebuild archive` 且 `CODE_SIGNING_ALLOWED=NO` → 打成 `Payload/RouteLens.app` 压成 ipa。**产出的 ipa 是未签名的**，必须自己签。

也可以不用 GitHub，把目录打包丢进 Codemagic（免费额度 500 分钟/月），选 iOS 构建，产物一样。

## 目录

```
project.yml                    XcodeGen 工程定义
RouteLens/
  RouteLensApp.swift           入口
  Models.swift                 数据模型 + 高德返回的宽松解析
  AmapClient.swift             高德 Web 服务（geocode / place / v5 driving / weather / regeo）
  OpenMeteo.swift              Open-Meteo（免 key，补逐小时与降水）
  Geometry.swift               点到折线距离、折线采样
  Store.swift                  主流程编排
  ContentView.swift            输入 + 比价表 + 天气
  DetailView.swift             单个方案：地图 / 数字 / 途经点 / 跳转
  MapPreview.swift             MapKit 画折线
  AppLink.swift                iosamap:// 唤起
  SettingsView.swift           Key 管理
  Assets.xcassets/             图标
tools/make_icon.py             生成图标（Pillow）
.github/workflows/build.yml    云编译出未签名 ipa
```

## 三条踩过的坑（写进代码了）

| 坑 | 表现 | 处理 |
|:--|:--|:--|
| `waypoints` 用竖线 `\|` 分隔 | **不报错**，路线看着正常，但根本没经过途经点 | 必须用分号 `;` |
| `infocode=10021` | `paths` 返回空，和「该策略无解」字段上分不开 | 隔 1.5 秒重试同一策略，不许跳过 |
| 取 `path.duration` | 拿不到 | `duration` 在 `cost` 里，path 根级没有 |

## 验收口径

永远只认两个数：**总里程 + 总收费**。容差：里程差 ≤5 km、收费差 ≤10 元。
不接受「推荐」「收费少」「时间最短」这些标签 —— 标签是算法的措辞，数字才是事实。

## 免责

数据来自高德开放平台与 Open-Meteo 的公开接口，仅供出行参考。实际路况、费率、限行政策会变，**途经点必须每次自己实测**。过路费以收费站实收为准。
