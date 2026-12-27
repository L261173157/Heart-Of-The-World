#!/usr/bin/env python3
"""隔离真实存档的 Godot 无头回归入口；退出码、完成标记与运行错误三重守闸。"""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parents[1]
CASES = {
    "equipment_receipt_encoding": (["-s", "tests/equipment_receipt_encoding_test.gd"], "=== EQUIPMENT RECEIPT ENCODING PASS"),
    "world_generation": (["-s", "tests/world_generation_test.gd"], "=== WORLD GENERATION PASS"),
    "world_stream_truth": (["-s", "tests/world_stream_truth_test.gd"], "=== WORLD STREAM TRUTH PASS"),
    "save_audit_regression": ([str(PROJECT / "tests/run_save_audit_regression_test.py")], "=== SAVE AUDIT LIFECYCLE PASS"),
    "bounty_position_audit": (["res://tests/bounty_position_audit_test.tscn", "--quit-after", "3000"], "=== BOUNTY POSITION AUDIT PASS"),
    "actor_lifecycle_audit": (["res://tests/actor_lifecycle_audit_test.tscn", "--quit-after", "3000"], "=== ACTOR LIFECYCLE AUDIT PASS"),
    "ios_export_safety": ([str(PROJECT / "tests/run_ios_export_safety_test.py")], "=== IOS EXPORT SAFETY PASS ==="),
    "mobile_reading_audit": (["res://tests/mobile_reading_audit_test.tscn", "--quit-after", "20000"], "=== MOBILE READING AUDIT PASS"),
    # This fixture counts one physics/process pair as 1/60s. Without fixed-fps,
    # a stalled process frame can consume several physics steps and invalidate
    # the counted input/attack intervals (not a wall-clock performance test).
    "hero_combat_timing": (["--fixed-fps", "60", "res://tests/hero_combat_timing_test.tscn", "--quit-after", "20000"], "=== HERO COMBAT TIMING PASS"),
    "common_combat": (["res://tests/common_combat_test.tscn", "--quit-after", "20000"], "=== COMMON COMBAT PASS"),
    "boss_moves": (["res://tests/boss_moves_test.tscn", "--quit-after", "20000"], "=== BOSS MOVES PASS"),
    "render_motion": (["res://tests/render_motion_test.tscn", "--quit-after", "10000"], "=== RENDER MOTION PASS"),
    "ecology_index": (["-s", "tests/ecology_index_test.gd"], "=== ECOLOGY INDEX PASS"),
    "map_performance": (["res://tests/map_performance_test.tscn", "--quit-after", "10000"], "=== MAP PERFORMANCE PASS"),
    "navigation_budget": (["res://tests/navigation_budget_test.tscn", "--quit-after", "30000"], "=== NAVIGATION BUDGET PASS"),
    "save_serialization": (["res://tests/save_serialization_test.tscn", "--quit-after", "10000"], "=== SAVE SERIALIZATION PASS"),
    "campaign_lore_contract": (["-s", "tests/campaign_lore_contract_test.gd"], "=== CAMPAIGN LORE CONTRACT PASS"),
    "campaign_reunion_compatibility": ([str(PROJECT / "tests/run_campaign_reunion_compatibility_test.py")], "=== CAMPAIGN REUNION COMPATIBILITY LIFECYCLE PASS"),
    "campaign_narrative_contract": (["-s", "tests/campaign_narrative_contract_test.gd"], "=== CAMPAIGN NARRATIVE CONTRACT PASS"),
    "quest_narrative_ui": (["res://tests/quest_narrative_ui_test.tscn", "--quit-after", "30000"], "=== QUEST NARRATIVE UI PASS"),
    "reward_feedback": (["res://tests/reward_feedback_test.tscn", "--quit-after", "1000"], "=== REWARD FEEDBACK PASS"),
    "chest_transaction": ([str(PROJECT / "tests/run_chest_transaction_test.py")], "=== CHEST TRANSACTION LIFECYCLE PASS ==="),
    "pickup_affordance": ([str(PROJECT / "tests/run_pickup_affordance_lifecycle_test.py")], "=== PICKUP AFFORDANCE LIFECYCLE PASS ==="),
    "quest_guidance_feedback": (["res://tests/quest_guidance_feedback_test.tscn", "--quit-after", "10000"], "=== QUEST GUIDANCE FEEDBACK PASS"),
    "equipment_earned_budget": ([str(PROJECT / "tests/run_equipment_earned_budget_test.py")], "=== EQUIPMENT EARNED BUDGET PASS ==="),
    "equipment_exploration_migration": (["res://tests/equipment_exploration_migration_test.tscn", "--quit-after", "1000"], "=== EQUIPMENT EXPLORATION MIGRATION PASS"),
    "equipment_attack_sources": (["res://tests/equipment_attack_sources_test.tscn", "--quit-after", "10000"], "=== EQUIPMENT ATTACK SOURCES PASS"),
    "equipment_service": (["res://tests/equipment_service_test.tscn", "--quit-after", "1000"], "=== EQUIPMENT SERVICE PASS"),
    "equipment_bag_ui": (["res://tests/equipment_bag_ui_test.tscn", "--quit-after", "20000"], "=== EQUIPMENT BAG UI PASS"),
    "equipment_domain": (["-s", "tests/equipment_domain_test.gd"], "EQUIPMENT DOMAIN TESTS PASSED"),
    "equipment_drops": (["-s", "tests/equipment_drops_test.gd"], "=== EQUIPMENT DROPS PASS"),
    "equipment_kill_integration": (["res://tests/equipment_kill_integration_test.tscn", "--quit-after", "10000"], "=== EQUIPMENT KILL INTEGRATION PASS"),
    "equipment_combat": (["res://tests/equipment_combat_test.tscn", "--quit-after", "10000"], "=== EQUIPMENT COMBAT PASS"),
    "equipment_particles": (["res://tests/equipment_particles_test.tscn", "--quit-after", "10000"], "=== EQUIPMENT PARTICLES PASS"),
    "equipment_persistence": ([str(PROJECT / "tests/run_equipment_persistence_test.py")], "=== EQUIPMENT PERSISTENCE LIFECYCLE PASS"),
    "campaign_walk_geometry": (["res://tests/campaign_walk_geometry_test.tscn", "--quit-after", "30000"], "=== CAMPAIGN WALK GEOMETRY PASS"),
    "campaign_dynamic_truth": (["res://tests/campaign_dynamic_truth_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_TRUTH_TEST PASS"),
    "campaign_regional_passage": (["res://tests/campaign_regional_passage_test.tscn", "--quit-after", "100000"], "=== CAMPAIGN REGIONAL PASSAGE PASS"),
    "campaign_feedback_layout": (["res://tests/campaign_feedback_layout_test.tscn", "--quit-after", "10000"], "=== CAMPAIGN FEEDBACK LAYOUT PASS"),
    "campaign_open_room_restore": (["res://tests/campaign_open_room_restore_test.tscn", "--quit-after", "10000"], "=== CAMPAIGN OPEN ROOM RESTORE PASS"),
    "campaign_earned_budget": ([str(PROJECT / "tests/run_campaign_earned_budget_test.py")], "=== CAMPAIGN EARNED BUDGET LIFECYCLE PASS"),
    "mobile_clipping": (["res://tests/mobile_clipping_test.tscn", "--quit-after", "10000"], "=== MOBILE CLIPPING PASS"),
    "mobile_scroll": (["res://tests/mobile_scroll_test.tscn", "--quit-after", "15000"], "=== MOBILE SCROLL PASS"),
    "campaign_resume_navigation": (["res://tests/campaign_resume_navigation_test.tscn", "--quit-after", "10000"], "=== CAMPAIGN RESUME NAVIGATION PASS"),

    "campaign_dynamic_copy_guard": (["res://tests/campaign_dynamic_copy_guard_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_COPY_GUARD_TEST PASS"),
    "campaign_dynamic_write_through": (["res://tests/campaign_dynamic_write_through_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_WRITE_THROUGH_TEST PASS"),
    "campaign_dynamic_rock_body": (["res://tests/campaign_dynamic_rock_body_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_ROCK_BODY_TEST PASS"),
    "campaign_cross_family": ([str(PROJECT / "tests/run_campaign_cross_family_test.py")], "=== CAMPAIGN CROSS FAMILY LIFECYCLE PASS"),
    "campaign_optional_adversarial": (["res://tests/campaign_optional_adversarial_test.tscn", "--quit-after", "100000"], "=== CAMPAIGN OPTIONAL ADVERSARIAL PASS"),
    "campaign_catalog_ledger": (["-s", "tests/campaign_catalog_ledger_test.gd"], "CAMPAIGN_CATALOG_LEDGER_TEST PASS"),
    "campaign_content_contract": (["-s", "tests/campaign_content_contract_test.gd"], "=== CAMPAIGN CONTENT CONTRACT PASS"),
    "campaign_world_facts": (["-s", "tests/campaign_world_facts_test.gd"], "CAMPAIGN_WORLD_FACTS_TEST PASS"),
    "campaign_dynamic_host": (["res://tests/campaign_dynamic_host_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_HOST_TEST PASS"),
    "campaign_dynamic_feasibility": (["res://tests/campaign_dynamic_feasibility_test.tscn", "--quit-after", "100000"], "CAMPAIGN_DYNAMIC_FEASIBILITY_TEST PASS"),
    "campaign_dynamic_adversarial": (["-s", "tests/campaign_dynamic_adversarial_test.gd"], "CAMPAIGN_DYNAMIC_ADVERSARIAL_TEST PASS"),
    "campaign_dynamic_lifecycle": ([str(PROJECT / "tests/run_campaign_dynamic_lifecycle_test.py")], "=== CAMPAIGN DYNAMIC LIFECYCLE PASS"),
    "campaign_dynamic_save_failure": ([str(PROJECT / "tests/run_campaign_dynamic_save_failure_test.py")], "=== CAMPAIGN DYNAMIC SAVE FAILURE PASS"),
    "campaign_optional_lifecycle": ([str(PROJECT / "tests/run_campaign_optional_lifecycle_test.py")], "=== CAMPAIGN OPTIONAL LIFECYCLE PASS"),
    "campaign_optional_outcomes": ([str(PROJECT / "tests/run_campaign_optional_outcomes_test.py")], "=== CAMPAIGN OPTIONAL OUTCOMES LIFECYCLE PASS"),
    "campaign_optional_geometry": (["res://tests/campaign_optional_geometry_test.tscn", "--quit-after", "100000"], "=== CAMPAIGN OPTIONAL GEOMETRY PASS"),
    "campaign_optional_placements": (["-s", "tests/campaign_optional_placements_test.gd"], "=== CAMPAIGN OPTIONAL PLACEMENTS PASS"),
    "campaign_service_receipts": (["-s", "tests/campaign_service_receipts_test.gd"], "CAMPAIGN_SERVICE_RECEIPTS_TEST PASS"),
    "campaign_complete_story": ([str(PROJECT / "tests/run_campaign_complete_story_test.py")], "=== CAMPAIGN COMPLETE STORY LIFECYCLE PASS ==="),
    "campaign_story_lifecycle": ([str(PROJECT / "tests/run_campaign_story_lifecycle_test.py")], "=== CAMPAIGN STORY LIFECYCLE PASS"),
    "campaign_reward_contract": (["-s", "tests/campaign_reward_contract_test.gd"], "CAMPAIGN_REWARD_CONTRACT_TEST PASS"),
    "campaign_ledger": (["-s", "tests/campaign_ledger_test.gd"], "CAMPAIGN_LEDGER_TEST PASS"),
    "campaign_layout": (["res://tests/campaign_layout_test.tscn", "--quit-after", "100000"], "=== CAMPAIGN LAYOUT PASS"),
    "campaign_acceptance": (["res://tests/campaign_acceptance_test.tscn", "--quit-after", "100000"], "=== CAMPAIGN ACCEPTANCE PASS"),
    "campaign_lifecycle": ([str(PROJECT / "tests/run_campaign_lifecycle_test.py")], "=== CAMPAIGN LIFECYCLE PASS"),
    "outpost_live_targets": (["res://tests/outpost_live_targets_test.tscn", "--quit-after", "100000"], "=== OUTPOST LIVE TARGETS PASS"),
    "outpost_live_targets_lifecycle": ([str(PROJECT / "tests/run_outpost_live_targets_lifecycle_test.py")], "=== OUTPOST LIVE TARGETS LIFECYCLE PASS"),
    "outpost_ledger": (["res://tests/outpost_ledger_test.tscn", "--quit-after", "10000"], "=== OUTPOST LEDGER PASS"),
    "outpost_layout": (["res://tests/outpost_layout_test.tscn", "--quit-after", "30000"], "=== OUTPOST LAYOUT PASS"),
    "outpost_chapter_contract": (["res://tests/outpost_chapter_contract_test.tscn", "--quit-after", "100000"], "=== OUTPOST CHAPTER CONTRACT PASS"),
    "outpost_chapter_lifecycle": ([str(PROJECT / "tests/run_outpost_chapter_lifecycle_test.py")], "=== OUTPOST CHAPTER LIFECYCLE PASS"),
    "camp_quest_core": (["res://tests/camp_quest_core_test.tscn", "--quit-after", "20000"], "=== CAMP QUEST CORE PASS"),
    "camp_pilot_contract": (["res://tests/camp_pilot_contract_test.tscn", "--quit-after", "30000"], "=== CAMP PILOT CONTRACT PASS"),
    "camp_pilot_lifecycle": ([str(PROJECT / "tests/run_camp_pilot_lifecycle_test.py")], "=== CAMP PILOT LIFECYCLE PASS"),
    "six_button_hud": (["res://tests/six_button_hud_test.tscn", "--quit-after", "20000"], "=== SIX BUTTON HUD PASS"),
    "kill_save_consistency": (["res://tests/kill_save_consistency_test.tscn", "--quit-after", "10000"], "=== KILL SAVE CONSISTENCY PASS"),
    "player_continuity": (["res://tests/player_continuity_test.tscn", "--quit-after", "10000"], "=== PLAYER CONTINUITY PASS"),
    "chest_attack_priority": (["res://tests/chest_attack_priority_test.tscn", "--quit-after", "10000"], "=== CHEST ATTACK PRIORITY PASS"),
    "enemy_mechanism": (["res://tests/enemy_mechanism_test.tscn", "--quit-after", "6000"], "=== ENEMY MECHANISM PASS"),
    "monster_growth_persistence": (["res://tests/monster_growth_persistence_test.tscn", "--quit-after", "10000"], "=== MONSTER GROWTH PERSISTENCE PASS"),
    "smoke": (["--quit"], None),
    "sim": (["-s", "tests/sim_test.gd"], "=== 全部测试通过 ==="),
    "frames": (["-s", "tests/frames_test.gd"], "失败 0）==="),
    "balance": (["-s", "tests/balance_test.gd"], "=== 平衡校验全部通过（带/反推/经济） ==="),
    "combat": (["res://tests/combat_test.tscn", "--quit-after", "100000"], "=== 战斗验证全部通过 ==="),
    "save": (["res://tests/save_test.tscn", "--quit-after", "5000"], "=== 存档验证全部通过 ==="),
    "save_lifecycle": ([str(PROJECT / "tests/run_save_lifecycle_test.py")], "=== 独立进程存档生命周期全部通过 ==="),
    "ui_flow": (["res://tests/ui_flow_test.tscn", "--quit-after", "8000"], "=== UI 流程冒烟全部通过 ==="),
    "projectile": (["res://tests/projectile_pool_test.tscn", "--quit-after", "5000"], "=== 弹幕池生命周期验证全部通过 ==="),
    "world": (["res://tests/world_persistence_test.tscn", "--quit-after", "10000"], "=== 世界持久化回归全部通过 ==="),
    "ui_visual": (["res://tests/ui_visual_test.tscn", "--quit-after", "8000"], "=== UI VISUAL REGRESSION PASSED"),
    "menu_layout": (["res://tests/menu_layout_test.tscn", "--quit-after", "8000"], "=== MENU LAYOUT REGRESSION PASSED"),
    "hd2d_live_rig": (["res://tests/hd2d_live_rig_test.tscn", "--quit-after", "12000"], "=== HD2D LIVE RIG PASS"),
    "hd2d_world_coverage": (["res://tests/hd2d_world_coverage.tscn", "--quit-after", "15000"], "=== HD2D WORLD COVERAGE PASS"),
    "actor_alignment": (["res://tests/actor_alignment_test.tscn", "--quit-after", "10000"], "=== ACTOR ALIGNMENT PASS"),
    "locomotion_cadence": (["res://tests/locomotion_cadence_test.tscn", "--quit-after", "8000"], "=== LOCOMOTION CADENCE PASS"),
    "animation": (["res://tests/animation_polish_test.tscn", "--quit-after", "8000"], "=== ANIMATION POLISH PASS"),
    "gameplay_combat": (["res://tests/gameplay_combat_test.tscn", "--quit-after", "100000"], "=== GAMEPLAY COMBAT PASS"),
    "gameplay_ecology": (["res://tests/gameplay_ecology_test.tscn", "--quit-after", "10000"], "=== 玩法生态回归全部通过"),
    "gameplay_world": (["res://tests/gameplay_world_test.tscn", "--quit-after", "10000"], "=== 玩法世界回归全部通过"),
    "gameplay_equipment": (["res://tests/gameplay_equipment_test.tscn", "--quit-after", "10000"], "=== GAMEPLAY EQUIPMENT PASSED"),
    "tree_edge_contacts": (["res://tests/tree_edge_contacts_test.tscn", "--quit-after", "10000"], "=== TREE EDGE CONTACTS PASS"),
    "tree_edge_navigation": (["res://tests/tree_edge_navigation_test.tscn", "--quit-after", "10000"], "=== TREE EDGE NAVIGATION PASS"),
    "gameplay_navigation": (["res://tests/gameplay_navigation_test.tscn", "--quit-after", "10000"], "=== GAMEPLAY NAVIGATION PASSED"),
    "boss_age_balance": (["res://tests/boss_age_balance_test.tscn", "--quit-after", "100000"], "=== BOSS AGE BALANCE PASS"),
    "ecology_feedback": (["res://tests/ecology_feedback_test.tscn", "--quit-after", "10000"], "=== ECOLOGY FEEDBACK PASSED"),
    "gameplay_choices_ui": (["res://tests/gameplay_choices_ui_test.tscn", "--quit-after", "10000"], "=== GAMEPLAY CHOICES UI PASSED"),
    "gameplay_tasks": (["res://tests/gameplay_tasks_test.tscn", "--quit-after", "10000"], "=== GAMEPLAY TASKS PASSED"),
    "mobile_controls": (["res://tests/mobile_controls_test.tscn", "--quit-after", "10000"], "=== MOBILE CONTROLS PASSED"),
    "combat_feedback": (["res://tests/combat_feedback_test.tscn", "--quit-after", "10000"], "=== COMBAT FEEDBACK PASS"),
    "town_interaction": (["res://tests/town_interaction_test.tscn", "--quit-after", "10000"], "=== TOWN INTERACTION PASS"),
    "camp_courtyard": (["res://tests/camp_courtyard_test.tscn", "--quit-after", "10000"], "=== CAMP COURTYARD PASS"),
    "quest_clarity": (["res://tests/quest_clarity_test.tscn", "--quit-after", "10000"], "=== QUEST CLARITY PASSED"),
    "quest_lifecycle": ([str(PROJECT / "tests/run_quest_lifecycle_test.py")], "=== QUEST LIFECYCLE PASSED ==="),
    "warrior_motion_assets": (["-s", "tools/generate_warrior_motion.gd", "--", "--check"], "=== WARRIOR MOTION ASSETS PASS ==="),
    "guard_counter": (["res://tests/guard_counter_test.tscn", "--quit-after", "20000"], "=== GUARD COUNTER PASS"),
    "guard_controls": (["res://tests/guard_controls_test.tscn", "--quit-after", "20000"], "=== GUARD CONTROLS PASS"),
    # Counts physics/process pairs as 60 Hz steps, like hero_combat_timing.
    "hero_slash_motion": (["--fixed-fps", "60", "res://tests/hero_slash_motion_test.tscn", "--quit-after", "10000"], "=== HERO SLASH MOTION PASS"),
    "directional_attack": (["res://tests/directional_attack_test.tscn", "--quit-after", "10000"], "=== DIRECTIONAL ATTACK PASS"),
    "weapon_effects": (["res://tests/weapon_effects_test.tscn", "--quit-after", "10000"], "=== WEAPON EFFECTS PASS"),
    "terrain_coherence": (["-s", "tests/terrain_coherence_test.gd"], "=== TERRAIN COHERENCE PASS"),
    "exploration_lifecycle": ([str(PROJECT / "tests/run_exploration_lifecycle_test.py")], "=== EXPLORATION LIFECYCLE PASSED ==="),
    "exploration_map": (["res://tests/exploration_map_test.tscn", "--quit-after", "10000"], "=== EXPLORATION MAP PASSED"),
    "knockback_response": (["res://tests/knockback_response_test.tscn", "--quit-after", "10000"], "=== KNOCKBACK RESPONSE PASS"),
    "hunt_eligibility": (["res://tests/hunt_eligibility_test.tscn", "--quit-after", "10000"], "=== HUNT ELIGIBILITY PASS"),
    "pacing_controller": (["res://tests/pacing_controller_test.tscn", "--quit-after", "10000"], "=== PACING CONTROLLER PASS"),
    "material_rewards": (["res://tests/material_rewards_test.tscn", "--quit-after", "10000"], "=== MATERIAL REWARDS PASS"),
    "pacing": (["res://tests/pacing_test.tscn", "--fixed-fps", "60", "--quit-after", "100000"], "=== 节奏验证全部通过 ==="),
}

# 已在修改前的 4.7 基线逐项记录：仅允许退出清理诊断，不放过物理/解析/运行错误。
EXIT_DIAGNOSTICS = (
    re.compile(r"ERROR: \d+ resources still in use at exit \(run with --verbose for details\)\."),
    re.compile(r"ERROR: \d+ RID allocations of type 'PN13RendererDummy14TextureStorage12DummyTextureE' were leaked at exit\."),
)

# Godot 4.7 的 ThemeDB 在首次资源导入之前读取项目默认字体。干净检出没有
# fontdata 时会先报这四条、随后成功导入字体。只允许引导轮的精确已知诊断；
# 紧接的第二轮严格导入及所有游戏测试仍拒绝它们，不能把真实缺字库当作通过。
_FONT_CACHE = "res://.godot/imported/NotoSansSC-Regular.ttf-4b8abad24b3b7f136d93d4ff5bc17cfc.fontdata"
BOOTSTRAP_DIAGNOSTICS = {
    f"ERROR: Cannot open file '{_FONT_CACHE}'.",
    f"ERROR: Failed loading resource: {_FONT_CACHE}.",
    "ERROR: Failed loading resource: res://assets/fonts/NotoSansSC-Regular.ttf.",
    "ERROR: Error loading custom project font 'res://assets/fonts/NotoSansSC-Regular.ttf'",
}


def unexpected_errors(case: str, output: str) -> list[str]:
    bad = []
    for line in output.splitlines():
        # Steam 版 Godot 在 Steam 客户端未运行（沙盒 HOME 也连不上 IPC）时打印
        # [S_API] 运行时消息，属发行版噪音而非脚本/物理/解析错误；官方版与 CI 无此输出。
        if line.startswith("[S_API"):
            continue
        if "SCRIPT ERROR:" in line or re.search(r"\bFAIL\b", line):
            bad.append(line)
        elif line.startswith("ERROR:"):
            if case == "bootstrap_import" and line in BOOTSTRAP_DIAGNOSTICS:
                continue
            if any(pattern.fullmatch(line) for pattern in EXIT_DIAGNOSTICS):
                continue
            # save_test 故意输入半截 JSON，验证旧进度保持不变；只豁免此精确诊断。
            if case == "save" and line == "ERROR: Parse JSON failed. Error at line 0: Unexpected character":
                continue
            bad.append(line)
    return bad


def run_case(name: str, args: list[str], marker: str | None, env: dict[str, str],
             godot: str, logs: Path, timeout: int) -> bool:
    if name == "campaign_complete_story":
        timeout = max(timeout, 3600)  # 从新档逐章实走，含三种路线组合和真实战斗。
    if name in {"campaign_reunion_compatibility", "campaign_regional_passage", "campaign_story_lifecycle", "campaign_optional_lifecycle", "campaign_optional_outcomes", "campaign_dynamic_lifecycle", "campaign_dynamic_save_failure", "campaign_cross_family", "campaign_earned_budget", "equipment_earned_budget"}:
        timeout = max(timeout, 1800)  # 六章实走、分支路线与团聚收束的独立进程链。
    command = ([sys.executable, args[0], godot] if args[0].endswith(".py")
               else [godot, "--headless", "--path", str(PROJECT), *args])
    if name in {"save_audit_regression", "campaign_reunion_compatibility", "campaign_complete_story", "campaign_cross_family", "campaign_earned_budget", "equipment_earned_budget", "equipment_persistence", "chest_transaction"}:
        command += ["--log-dir", str(logs / name)]
    print(f"[{name}] 开始", flush=True)
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True,
                          start_new_session=os.name == "posix") as process:
        try:
            output, _ = process.communicate(timeout=timeout)
            code = process.returncode
        except subprocess.TimeoutExpired:
            # 冷启动回归会再起一个 Godot；只杀父进程会遗留子进程与管道，
            # communicate 继续等管道关闭，实际绕过时间上限。POSIX 整组终止。
            if os.name == "posix":
                os.killpg(process.pid, signal.SIGKILL)
            else:
                process.kill()
            output, _ = process.communicate()
            output += f"\nTIMEOUT: {timeout}s\n"
            code = 124
    (logs / f"{name}.log").write_text(output, encoding="utf-8")
    errors = unexpected_errors(name, output)
    complete = marker is None or marker in output
    passed = code == 0 and complete and not errors
    print(f"[{name}] {'PASS' if passed else 'FAIL'} exit={code} completed={complete} "
          f"unexpected_errors={len(errors)} log={logs / (name + '.log')}", flush=True)
    if name == "bootstrap_import":
        count = sum(line in BOOTSTRAP_DIAGNOSTICS for line in output.splitlines())
        if count:
            print(f"[bootstrap_import] 初次字体就绪前诊断 {count} 条；下一轮仍须严格通过", flush=True)
    if not passed:
        print("\n".join(errors[:20]), flush=True)
        print("\n".join(output.splitlines()[-50:]), flush=True)
    return passed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--only", help="逗号分隔的测试名；默认全部")
    parser.add_argument("--log-dir", type=Path, default=Path(tempfile.mkdtemp(prefix="hotw-test-logs-")))
    parser.add_argument("--timeout", type=int, default=900, help="每项检查的秒数上限")
    opts = parser.parse_args()
    names = opts.only.split(",") if opts.only else list(CASES)
    unknown = set(names) - CASES.keys()
    if unknown:
        parser.error("未知测试：" + ", ".join(sorted(unknown)))
    godot = shutil.which(opts.godot)
    if not godot:
        parser.error("未找到 Godot：" + opts.godot)
    logs = opts.log_dir.resolve()
    logs.mkdir(parents=True, exist_ok=True)
    results = []
    with tempfile.TemporaryDirectory(prefix="hotw-test-state-") as temp:
        base = Path(temp)
        env = os.environ.copy()
        # Godot 在 Linux 以 XDG 路径为准；HOME 与启动档也单独配置，供子进程继承。
        for key, relative in {"HOME": "home", "XDG_CONFIG_HOME": "config",
                              "XDG_CACHE_HOME": "cache", "XDG_DATA_HOME": "data"}.items():
            path = base / relative
            path.mkdir()
            env[key] = str(path)
        env.pop("HOTW_TEST_SAVE", None)
        version = subprocess.run([godot, "--headless", "--version"], env=env,
                                 capture_output=True, text=True, check=True).stdout.strip()
        print("Godot:", version, flush=True)
        # 冷检出先完成资源引导，再以严格模式重新启动核验；游戏测试没有豁免。
        if not run_case("bootstrap_import", ["--editor", "--import"], None, env, godot, logs, opts.timeout):
            return 1
        if not run_case("import", ["--editor", "--import"], None, env, godot, logs, opts.timeout):
            return 1
        for name in names:
            # 启动夹具也复制到沙盒：即使某测试意外启用保存，也不会覆盖仓库夹具。
            startup = base / f"{name}-startup.json"
            shutil.copyfile(PROJECT / "tests/fixtures/test_save.json", startup)
            env["HOTW_TEST_SAVE"] = str(startup)
            args, marker = CASES[name]
            results.append(run_case(name, args, marker, env, godot, logs, opts.timeout))
    print(f"完成：{sum(results)}/{len(results)} 通过；日志 {logs}", flush=True)
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
