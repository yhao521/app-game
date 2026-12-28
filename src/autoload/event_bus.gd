extends Node
## 全局事件总线：用于跨界面的轻量通知（不承载游戏逻辑）。

signal run_updated
signal toast_requested(message: String)
