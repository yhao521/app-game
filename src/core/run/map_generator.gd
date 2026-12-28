class_name MapGenerator
extends RefCounted
## 根据章节模板生成 8 层试炼地图（每层 1~2 个可选节点）。


static func generate(chapter: Dictionary, _run_seed: int) -> Array:
	var layers: Array = []
	var templates: Array = chapter.get("layers", [])
	for layer_idx in range(templates.size()):
		var nodes: Array = []
		var choices: Array = templates[layer_idx]
		for j in range(choices.size()):
			var node: Dictionary = choices[j].duplicate(true)
			node["id"] = "n_%d_%d" % [layer_idx, j]
			node["layer"] = layer_idx
			nodes.append(node)
		layers.append(nodes)
	return layers
