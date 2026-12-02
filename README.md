<div align="center">
  <img src="docs/assets/app-icon.png" width="92" alt="NotchDay 图标">
  <h1>NotchDay</h1>
  <p>把光标移到 MacBook 刘海，切歌、看日程，或查看今天的使用时间。</p>
  <p><strong>macOS 26 及以上 · Apple Silicon</strong>　<a href="https://github.com/SaturdayF/NotchDay/releases/latest">下载最新版</a></p>
</div>

## 从刘海开始

下载 Release 中的 ZIP，解压后将 <code>NotchDay.app</code> 放进「应用程序」并打开。将光标移到刘海上或点击展开，通过左侧圆点或滚轮切换卡片。右键刘海打开设置，在「NotchDay」调整卡片顺序和显隐，在「Mac Duo」预览开合盖景深。

<table>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/01-music.png" width="100%" alt="音乐卡片中的示例曲目、进度条与播放按钮"><br><strong>Apple Music</strong><br>收起时保留封面和动态短条。展开可拖动进度、切歌、随机播放，或打开声音输出设置。</td>
<td width="50%" valign="top"><img src="docs/screenshots/02-activity.png" width="100%" alt="活动卡片中的小时分布与 App、网站用时排行"><br><strong>App 与网站活动</strong><br>查看今日总时长、每小时分布和使用排行。点击标题可打开系统屏幕时间报告。</td>
</tr>
<tr>
<td valign="top"><img src="docs/screenshots/03-agenda.png" width="100%" alt="今天和明天两栏示例日程"><br><strong>日程与提醒</strong><br>今天与明天并排展示。到期的未完成提醒和日历事件都可点击，在对应的系统 App 中打开。</td>
<td valign="top"><img src="docs/screenshots/05-storage.png" width="100%" alt="储存空间卡片中的示例容量、趋势曲线与区间选择"><br><strong>储存空间</strong><br>从最近一天切换到全部历史。悬停紫色曲线查看记录点，标题直达系统储存空间设置。</td>
</tr>
<tr>
<td valign="top"><img src="docs/screenshots/04-lock.png" width="100%" alt="锁屏时白色锁扣位于刘海左侧"><br><strong>锁屏白锁</strong><br>锁屏时音乐淡出，白锁滑入刘海。解锁时锁扣打开并收回，可在设置中预览。</td>
<td valign="top"><img src="docs/screenshots/06-mac-duo.png" width="100%" alt="开合盖景深示意：合盖时画面倾斜压暗，开盖时恢复"><br><strong>Mac Duo 景深</strong><br>在配有铰链角度传感器的 MacBook 上，内置屏画面随合盖角度倾斜、模糊、压暗。可单独开启开盖效果。</td>
</tr>
</table>

卡片图使用演示数据。Mac Duo 图为效果示意，可在设置中点击「预览合盖」或「预览开盖」体验实际动画。

## 储存曲线怎么读

亮屏时每小时记录一次启动卷用量。熄屏或休眠时暂停；唤醒时若距上次采样已满一小时，立即补记当前值。一天视图保留缺测时段，较长区间按时间段汇总。0.5.5 将渐变填充和趋势线绘制在同一画布上，悬停时仍可沿曲线查看采样点。

## 权限与本机数据

| 功能 | 启用方式与数据用途 |
| --- | --- |
| 音乐 | 在系统「自动化」权限中允许 NotchDay 控制「音乐」，用于读取曲目和执行播放操作。 |
| 日程 | 在卡片中分别连接日历和提醒事项，两项权限可独立授予。 |
| 活动统计 | 通过「完全磁盘访问」授权后选择「重新读取」。统计来自本机 CoreDuet 记录，其覆盖范围和更新时间可能与系统屏幕时间不同。 |
| 储存空间 | 读取卷容量，在本机按月保存用量记录。无需额外授权。 |
| Mac Duo | 启用景深需要屏幕录制权限。合盖时可选择实时画面或单帧，画面在本机内存中处理。 |

## 从源码构建

需要 Apple Silicon Mac、macOS 26 或更新版本，以及带 Swift 6.2 或更新版本的 Xcode。Release 中的应用使用本地临时签名。也可以从源码构建并启动：

```sh
git clone https://github.com/SaturdayF/NotchDay.git
cd NotchDay
./Scripts/build-app.sh --install
```

构建脚本通过 Swift Package Manager 编译，使用 Xcode 编译图标，再签名打包。省略 <code>--install</code> 可仅生成项目内的预览 App。

景深效果改编自 [Mac Duo](https://github.com/sumimakito/Mac-Duo)，发布包附有 [Apache 2.0 许可证](App/Mac-Duo-LICENSE)和[归属说明](App/Mac-Duo-NOTICE)。刘海交互参考 [Atoll](https://github.com/Ebullioscopic/Atoll)，窗口接口参考 [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow)。
