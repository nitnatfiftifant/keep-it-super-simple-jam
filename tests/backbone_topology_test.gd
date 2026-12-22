
extends Node

const Generator = preload(
	"res://abstract_level/generation/backbone_topology_generator.gd"
)

const SEED_COUNT := 200


func _ready() -> void:
	_run_test()


func _run_test() -> void:
	print("=== BACKBONE TOPOLOGY REGRESSION TEST ===")

	var tested := 0
	var total_nodes := 0
	var total_edges := 0
	var min_cycles := 999
	var max_cycles := 0

	for branch_count in range(2, 7):
		for seed_value in range(SEED_COUNT):
			var topology: Dictionary = Generator.generate(
				seed_value,
				branch_count
			)

			var evaluation: Dictionary = topology.get(
				"evaluation",
				{}
			)

			if not bool(evaluation.get("valid", false)):
				_fail(
					"Invalid topology: seed=%d branches=%d issues=%s"
					% [
						seed_value,
						branch_count,
						str(evaluation.get("issues", []))
					]
				)
				return

			if int(evaluation.get("cycle_rank", 0)) < 1:
				_fail("Missing loop: seed=%d" % seed_value)
				return

			if int(evaluation.get("connected_count", 0)) != int(
				evaluation.get("node_count", -1)
			):
				_fail("Disconnected graph: seed=%d" % seed_value)
				return

			if int(evaluation.get("branch_count", 0)) < 2:
				_fail("Too few branches: seed=%d" % seed_value)
				return

			# Determinism check
			var repeated: Dictionary = Generator.generate(
				seed_value,
				branch_count
			)

			if topology.get("nodes") != repeated.get("nodes"):
				_fail("Non-deterministic nodes: seed=%d" % seed_value)
				return

			if topology.get("edges") != repeated.get("edges"):
				_fail("Non-deterministic edges: seed=%d" % seed_value)
				return

			tested += 1
			total_nodes += int(evaluation.get("node_count", 0))
			total_edges += int(evaluation.get("edge_count", 0))

			var cycles := int(evaluation.get("cycle_rank", 0))
			min_cycles = mini(min_cycles, cycles)
			max_cycles = maxi(max_cycles, cycles)

	print("[SUCCESS] Tested combinations: %d" % tested)
	print("[SUCCESS] All graphs are connected.")
	print("[SUCCESS] Every graph has at least one cycle.")
	print("[SUCCESS] Generation is deterministic.")

	print("Average nodes: %.2f" % (float(total_nodes) / tested))
	print("Average edges: %.2f" % (float(total_edges) / tested))
	print("Cycle rank range: %d - %d" % [min_cycles, max_cycles])

	print("=== TEST PASSED ===")


func _fail(message: String) -> void:
	push_error(message)
	print("[FAILED] " + message)
	print("=== TEST FAILED ===")
