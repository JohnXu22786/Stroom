#!/usr/bin/env python3
"""Run one Stroom-owned CI group and verify test ownership is complete."""

from __future__ import annotations

import argparse
import fnmatch
import re
import subprocess
import sys
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[2]
TEST_ROOT = REPO_ROOT / "tests"

# These are product responsibilities. Paths under pages/, services/, widgets/,
# providers/, models/ and utils/ first belong to the feature they exercise.
FUNCTIONAL_SUITES: dict[str, tuple[str, ...]] = {
    "component-integrations": (
            "anki/**",
            "catcatch/**",
            "pages/catcatch_page_test.dart",
            "pages/catcatch_page_constrained_rows_test.dart",
            "pages/catcatch_empty_state_layout_test.dart",
            "pages/browser_*_test.dart",
            "browser_page_test.dart",
            "providers/catcatch_provider_test.dart",
            "services/browser_cookie_service_test.dart",
            "services/userscript_http*_test.dart",
            "utils/mermaid_folder_name_lock_test.dart",
            "utils/mermaid_templates_test.dart",
            "utils/mermaid_rule_test.dart",
            "utils/mermaid_extra_test.dart",
            "widgets/mermaid_render_widget*_test.dart",
            "widgets/mermaid_canvas_test.dart",
            "pages/content/mermaid_*_test.dart",
            "pages/content/text_storage_page_mermaid_return_test.dart",
        ),
    "chat-ai-core": (
            "chat_*_test.dart",
            "assistant_test.dart",
            "assistant_send_resolution_test.dart",
            "models/remote_assistant_catalog_test.dart",
            "reasoning_param*_test.dart",
            "custom_param*_test.dart",
            "find_effort_param_test.dart",
            "tool_call_serialization_test.dart",
            "models/*message*_test.dart",
            "models/*tool_call*_test.dart",
            "models/mcp*_test.dart",
            "models/reasoning_event_test.dart",
            "models/attachment_base64_test.dart",
            "services/*chat*_test.dart",
            "services/responses_image_persistence_test.dart",
            "services/responses_protocol_test.dart",
            "services/provider_file_reference_test.dart",
            "services/provider_file_upload_streaming_test.dart",
            "services/anthropic_provider_test.dart",
            "services/presentation_only_tool_history_test.dart",
            "services/assistant_catalog_service_test.dart",
            "services/assistant_market_cache_test.dart",
            "services/bundled_official_assistant_catalog_test.dart",
            "services/provider_model_migration_test.dart",
            "services/llm_parameter_resolution_test.dart",
            "services/assistant_prompt_safety_review_test.dart",
            "services/assistant_tool_policy_test.dart",
            "services/assistant_update_service_test.dart",
            "services/context_manager_test.dart",
            "services/mcp*_test.dart",
            "services/openai_file_service_test.dart",
            "services/sse_data_line_test.dart",
            "services/http_tool_api_key_test.dart",
            "services/todo_tool_service_test.dart",
            "services/web_search_service_test.dart",
            "services/parse_stream_error_body_test.dart",
            "services/reasoning_param_type_test.dart",
            "services/sse_client_web_test.dart",
            "services/dio_exception_handling_test.dart",
            "services/custom_param*_test.dart",
            "providers/conversation*_test.dart",
            "providers/official_assistant_migration_test.dart",
            "providers/chat*_test.dart",
            "providers/responses_provider_test.dart",
            "providers/mcp*_test.dart",
            "providers/system_assistant_provider_test.dart",
            "providers/api_headers_test.dart",
            "providers/context_management_settings_test.dart",
            "providers/provider_config*_test.dart",
            "providers/provider_entries_legacy_effort_migration_test.dart",
            "pages/mcp_server_config_page_test.dart",
            "providers/temporary_conversation_test.dart",
            "utils/model_order_test.dart",
            "utils/attachment_preview_lifecycle_test.dart",
            "markdown_delimiter_syntax_test.dart",
            "markdown_email_autolink_test.dart",
            "providers/assistant_startup_catalog_test.dart",
        ),
    "chat-ai-ui": (
            "reasoning_section_animation_test.dart",
            "widgets/llm/jumping_dots_test.dart",
            "widgets/chat_error_heading_layout_test.dart",
            "pages/assistant/assistant_*_test.dart",
            "pages/assistant_pages_test.dart",
            "qa/assistant_params_capture_test.dart",
            "pages/assistant_custom_param_dialog_test.dart",
            "pages/llm_model_config_page_constrained_endpoint_label_test.dart",
            "pages/settings/model_config_shared_hint_test.dart",
            "pages/chat/**",
            "pages/chat_page/**",
            "pages/settings/llm_*_test.dart",
            "qa/llm_param_settings_capture_test.dart",
            "pages/settings/provider_*_test.dart",
            "pages/settings/settings_page_system_assistant_test.dart",
            "pages/settings/topic_selection_page_test.dart",
            "pages/conversation_delete_journal_failure_test.dart",
            "widgets/topic_item_status_test.dart",
            "utils/attachment_preview_path_test.dart",
            "widgets/conversations*_test.dart",
            "widgets/chat_conversation_state_test.dart",
            "widgets/temporary_conversation_confirmation_test.dart",
            "widgets/temporary_conversations_page_test.dart",
            "qa/temporary_countdown_capture_test.dart",
            "qa/assistant_card_scaled_grid_capture_test.dart",
            "qa/round13_llm_shared_hints_capture_test.dart",
            "widgets/reasoning*_test.dart",
            "widgets/tool_call_card_test.dart",
            "widgets/message_attachment_preview_test.dart",
            "widgets/chat_attachment_panel_test.dart",
            "widgets/message_search_test.dart",
            "widgets/search_panel_hint_test.dart",
            "widgets/search_markdown_highlight_test.dart",
            "widgets/chat_file_picker*_test.dart",
            "widgets/mcp_*_test.dart",
            "qa/assistant_sidebar_scaled_capture_test.dart",
            "pages/assistant/skill_picker_test.dart",
            "pages/assistant_official_market_tab_test.dart",
            "pages/camera_capture_settings_page_test.dart",
            "pages/capabilities_page_test.dart",
            "pages/llm_account_management_page_test.dart",
            "pages/settings/capability_navigation_test.dart",
            "pages/settings/media_provider_config_editor_test.dart",
            "pages/settings/media_provider_setup_page_test.dart",
            "pages/settings/temporary_conversation_retention_test.dart",
            "pages/settings/tools_pane_test.dart",
            "provider_surfaces_test.dart",
            "providers/kimi_web_stream_test.dart",
            "providers/llm_routed_chat_provider_test.dart",
            "providers/provider_credential_link_test.dart",
            "providers/provider_service_credential_candidate_test.dart",
            "providers/synced_credential_persistence_test.dart",
            "providers/temporary_conversation_settings_provider_test.dart",
            "services/camera_capture_preferences_test.dart",
            "services/capability_permissions_test.dart",
            "services/chemical_structure_skill_test.dart",
            "services/deepseek_personal_adapter_test.dart",
            "services/llm_account_migration_service_test.dart",
            "services/llm_routing_service_test.dart",
            "services/skill_library_test.dart",
            "services/skill_load_receipt_test.dart",
            "services/skill_protocol_test.dart",
            "services/skill_tool_service_test.dart",
            "services/synced_routing_test.dart",
            "services/zed_keychain_import_test.dart",
            "utils/chat_thumbnail_loader_test.dart",
            "widgets/contextual_action_menu_test.dart",
            "widgets/inline_camera_capture_test.dart",
            "widgets/intelligent_ui_block_test.dart",
            "widgets/intelligent_ui_integration_test.dart",
        ),
    "files-data": (
            "data_*_test.dart",
            "services/attachment_storage_test.dart",
            "services/attachment_recovery_test.dart",
            "pages/attachment_health_page_test.dart",
            "services/attachment_storage_delete_rollback_test.dart",
            "services/storage_service_test.dart",
            "services/backup*_test.dart",
            "services/data_*_test.dart",
            "services/manifest*_test.dart",
            "services/snapshot_service_test.dart",
            "services/batch_rename_presets_test.dart",
            "providers/folder_operations_test.dart",
            "providers/folder*_test.dart",
            "utils/backup_archive_path_test.dart",
            "utils/atomic_file_test.dart",
            "utils/atomic_file_platform_*_test.dart",
            "utils/batch_rename*_test.dart",
            "utils/content_hash_save_lock_test.dart",
            "utils/cross_tab_folder_isolation_test.dart",
            "utils/file_picker_utils_test.dart",
            "utils/folder_copy_lock_test.dart",
            "utils/folder_membership_lock_test.dart",
            "utils/folder_operation_rollback_test.dart",
            "utils/folder_path_utils_test.dart",
            "utils/folder_path_console_names_test.dart",
            "utils/storage_file_publication_test.dart",
            "utils/video_player_cleanup_test.dart",
            "utils/web_file_store_blob_stub_test.dart",
            "utils/tts_audio_saver_test.dart",
            "utils/tts_storage_service_test.dart",
            "utils/tts_storage_service_native_test.dart",
            "utils/*manifest*_test.dart",
            "utils/natural_sort_test.dart",
            "utils/sort_config_test.dart",
            "pages/backup_restore_page_test.dart",
            "pages/backup_restore_info_dialog_test.dart",
            "pages/backup_restore_constrained_text_test.dart",
            "widgets/backup_operation_error_dialog_test.dart",
            "widgets/backup_restore_result_dialogs_test.dart",
            "widgets/clear_selected_data_confirmation_dialog_test.dart",
            "pages/files_page*_test.dart",
            "pages/content/text_storage_shared_test.dart",
            "pages/content/text_storage_page_empty_file_test.dart",
            "pages/content/text_storage_name_collision_test.dart",
            "pages/video_gallery_action_height_test.dart",
            "pages/video_gallery_duration_badge_test.dart",
            "widgets/batch_rename*_test.dart",
            "widgets/file_manager*_test.dart",
            "widgets/file_preview_test.dart",
            "widgets/folder_picker_dialog_test.dart",
            "widgets/selection_bottom_bar_test.dart",
        ),
    "media-processing": (
            "models/ocr_output_template_localization_test.dart",
            "services/asr*_test.dart",
            "services/background_task_snapshot_log_redaction_test.dart",
            "services/ocr*_test.dart",
            "providers/background_task_provider_test.dart",
            "providers/ocr*_test.dart",
            "providers/tts_config_persistence_test.dart",
            "providers/tts_provider_volume_test.dart",
            "providers/custom_trim_presets_async_test.dart",
            "providers/tts_save_cancellation_test.dart",
            "providers/tts_state_shared_test.dart",
            "providers/tts_stream_playback_test.dart",
            "providers/tts_stream_fallback_test.dart",
            "utils/ocr_page_failure_summary_test.dart",
            "utils/ocr_request_size_failure_summary_test.dart",
            "utils/ocr_diagnostics_test.dart",
            "utils/asr_evaluation_test.dart",
            "utils/audio*_test.dart",
            "utils/ocr_image_payload_test.dart",
            "tts_text_import_test.dart",
            "utils/image_send_compressor_test.dart",
            "utils/edited_image_metadata_test.dart",
            "utils/image_thumbnail_loader_test.dart",
            "utils/video_thumbnail_temp_file_test.dart",
            "utils/partial_import_refresh_test.dart",
            "utils/system_gallery_picker_localization_test.dart",
            "utils/system_gallery_picker_limits_test.dart",
            "utils/web_thumbnail_test.dart",
            "utils/record_models_test.dart",
            "pages/video_gallery_web_source_test.dart",
            "pages/gallery_camera_empty_image_test.dart",
            "pages/content/audio*_test.dart",
            "pages/content/extended_image_editor_page_test.dart",
            "pages/extended_image_editor_tool_bounds_test.dart",
            "pages/content/gallery_viewer_page_test.dart",
            "pages/gallery_shared_test.dart",
            "widgets/voice_batch_add_page_test.dart",
            "pages/content/image_editor_page_test.dart",
            "pages/content/image_editor_route_test.dart",
            "pages/video_gallery_shared_test.dart",
            "pages/content/ocr*_test.dart",
            "pages/content/media_preview_sheet_test.dart",
            "pages/content/media_preview_sheet_scroll_test.dart",
            "qa/media_preview_sheet_scroll_capture_test.dart",
            "pages/media_preview_audio_classification_test.dart",
            "pages/audio_player_shared_test.dart",
            "widgets/audio_player_selection_toolbar_test.dart",
            "pages/settings/asr_page_test.dart",
            "pages/settings/asr_model_config_constrained_text_test.dart",
            "pages/settings/simple_model_config_constrained_text_test.dart",
            "pages/model_config_page_audio_disposal_test.dart",
            "pages/settings/model_config_numeric_range_test.dart",
            "pages/settings/model_config_page_save_test.dart",
            "pages/settings/ocr_model_config_constrained_text_test.dart",
            "pages/settings/ocr_model_config_page_test.dart",
            "pages/model_config_shared_trim_badge_test.dart",
            "pages/settings/tts_create_page_test.dart",
            "pages/tts_page_lifecycle_test.dart",
            "pages/voice_batch_add_page_test.dart",
            "pages/voice_editor_shared_test.dart",
            "pages/compact_row_constrained_labels_test.dart",
            "pages/voice_editor_actions_reflow_test.dart",
            "pages/asr_page_lifecycle_test.dart",
            "pages/ocr/ocr_shared_test.dart",
            "widgets/app_media_picker_dialog_test.dart",
            "widgets/gallery_choice_dialog_test.dart",
            "widgets/save_to_folder_selector_test.dart",
            "widgets/album_preview_chip_test.dart",
            "widgets/image_preview_dialog_test.dart",
        ),
    "text-math": (
            "markdown_commonmark_cases_test.dart",
            "markdown_task_list_test.dart",
            "markdown_unicode_scalars_test.dart",
            "markdown_alert_boundary_test.dart",
            "markdown_image_title_escape_test.dart",
            "math_3d*_test.dart",
            "models/math*_test.dart",
            "utils/mhchem_syntax_test.dart",
            "widgets/code_block_source_widget_test.dart",
            "widgets/code_editor_field_test.dart",
            "widgets/code_line_number_gutter_test.dart",
            "widgets/html_code_block_widget_test.dart",
            "widgets/markdown_config_copy_test.dart",
            "widgets/markdown_invalid_link_uri_test.dart",
            "widgets/markdown_widgets_test.dart",
            "widgets/markdown_widget_toc_controller_test.dart",
            "widgets/markdown_table_style_test.dart",
            "markdown_list_marker_bounds_test.dart",
            "widgets/math*_test.dart",
            "pages/content/math_drawing_integration_test.dart",
            "pages/content/text_preview_edit_page_test.dart",
            "widgets/science/**",
        ),
    "tasks-workflow": (
            "task_flow/**",
            "pages/home_media_selection_dialog_test.dart",
            "pages/task_list_shared_test.dart",
            "pages/unified_task_list/file_opener_media_test.dart",
            "pages/unified_task_list/**",
            "widgets/unified_task_list_test.dart",
            "widgets/task_list_tabs_test.dart",
            "widgets/running_elapsed_label_test.dart",
        ),
    "application-shared": (
            "l10n/**",
            "startup/**",
            "services/background_service_android_wakelock_test.dart",
            "services/android_background_service_manifest_test.dart",
            "services/android_background_service_dispose_test.dart",
            "services/app_log_service_test.dart",
            "services/operation_log_test.dart",
            "services/background_service_test.dart",
            "services/bundled_asset_licenses_test.dart",
            "services/connectivity_test_localization_test.dart",
            "services/connectivity_test_service_test.dart",
            "services/desktop_app_service_test.dart",
            "services/macos_menu_service_test.dart",
            "services/window_manager_legacy_stub_test.dart",
            "services/ios_continued_task_service_test.dart",
            "services/notification_service_test.dart",
            "pages/notification_settings_page_test.dart",
            "pages/notification_feedback_lab_page_test.dart",
            "pages/notification_read_archive_page_test.dart",
            "providers/notification_provider_test.dart",
            "providers/long_running_progress_provider_test.dart",
            "widgets/notification_flow_overlay_test.dart",
            "widgets/notification_flow_ball_test.dart",
            "widgets/notification_progress_ring_test.dart",
            "widgets/notification_ball_avoidance_test.dart",
            "widgets/notification_obstacle_tracking_test.dart",
            "widgets/notification_lifecycle_stress_test.dart",
            "widgets/island_feedback_test.dart",
            "widgets/transient_feedback_policy_test.dart",
            "widgets/notification_flow_capture_test.dart",
            "services/startup_preferences_io_test.dart",
            "providers/update_provider_test.dart",
            "providers/locale_provider_test.dart",
            "utils/app_version_test.dart",
            "utils/byte_lru_cache_test.dart",
            "utils/duration_parser_test.dart",
            "utils/format_file_size_test.dart",
            "utils/http_utils_test.dart",
            "utils/pop_animation_test.dart",
            "utils/system_pick_utils_test.dart",
            "widgets/connectivity_test_dialog_test.dart",
            "widgets/constrained_text_test.dart",
            "widgets/constrained_input_hint_test.dart",
            "widgets/background_service_control_buttons_test.dart",
            "widgets/modal_bottom_sheet_constraints_test.dart",
            "widgets/release_error_widget_test.dart",
            "widgets/quit_confirmation_dialog_test.dart",
            "widgets/tap_outside_unfocus_test.dart",
            "widgets/drag_sort_area_test.dart",
            "widgets/preview_chip_test.dart",
            "widgets/shared_popup_menu_destructive_dividers_test.dart",
            "widgets/stroom_menu_style_test.dart",
            "widgets/transform_stretch_overscroll_test.dart",
            "widgets/update_dialog_test.dart",
            "widgets/version_info_dialog_test.dart",
            "qa/round11_static_input_hints_capture_test.dart",
            "qa/round12_llm_model_reasoning_hints_capture_test.dart",
            "qa/round13_fixed_label_controls_test.dart",
            "qa/bottom_action_bars_layout_test.dart",
            "qa/round13_native_input_hints_capture_test.dart",
            "pages/application_quit_confirmation_test.dart",
            "pages/application_startup_update_test.dart",
            "pages/background_optimization_page_test.dart",
            "pages/platform_tutorial_page_test.dart",
            "pages/home_page_home_content_test.dart",
            "pages/home_page_short_screen_test.dart",
            "pages/home_page_navigation_labels_test.dart",
            "pages/home_status_counts_test.dart",
            "pages/log_viewer_page_test.dart",
            "pages/navigation_main_pages_test.dart",
            "built_in_content_localization_test.dart",
            "pages/settings/settings_page_test.dart",
            "pages/settings_page_about_constrained_labels_test.dart",
            "pages/theme_display_settings_page_test.dart",
        ),
}

# Several product areas run together to share Flutter setup. UI checks run in
# their own groups, while functional ownership remains attached to each test.
FUNCTIONAL_TO_CI_GROUP: dict[str, str] = {
    "component-integrations": "component-integrations",
    "chat-ai-core": "chat-ai-core",
    "chat-ai-ui": "chat-ai-ui",
    "files-data": "files-data",
    "media-processing": "built-in-components",
    "text-math": "built-in-components",
    "tasks-workflow": "tasks-workflow",
    "application-shared": "application-shared",
}

# These tests require a browser runtime and are executed by dedicated Chrome
# steps in .github/workflows/ci.yml, not by the native Flutter test runner.
BROWSER_ONLY_TESTS: dict[str, str] = {
    "task_flow/task_flow_scheduler_web_test.dart": "tasks-workflow",
    "services/sse_client_web_connect_test.dart": "chat-ai-core",
    "services/userscript_http_web_test.dart": "component-integrations",
    "services/assistant_catalog_transport_web_test.dart": "component-integrations",
    "utils/tts_storage_service_test.dart": "application-shared",
    "utils/web_file_store_blob_web_test.dart": "built-in-components",
    "widgets/science/science_worker_web_test.dart": "built-in-components",
}

CI_GROUPS: tuple[str, ...] = (
    "component-integrations",
    "built-in-components",
    "chat-ai-core",
    "tasks-workflow",
    "files-data",
    "application-shared",
    "chat-ai-ui",
    "feature-ui",
)


def is_feature_ui_test(path: str) -> bool:
    """Route widget tests to UI jobs and leave logic tests with their feature."""
    source = (TEST_ROOT / path).read_text(encoding="utf-8")
    # `testWidgets` is also used by service tests that need Flutter's test
    # binding, so require an operation that actually builds or inspects UI.
    builds_or_operates_widgets = re.search(
        r"\b(?:pumpWidget|pumpAndSettle|pumpFrames)\s*\("
        r"|\bfind\.(?:text|by\w+|ancestor|descendant)\b"
        r"|\b(?:tester|t|widgetTester)\."
        r"(?:pump|tap|enterText|drag|longPress|scrollUntilVisible|ensureVisible|"
        r"widget|state|element|renderObject|sendKeyEvent|takeException)\s*\(",
        source,
    )
    # This test inspects the rendered Markdown spans directly without a
    # WidgetTester, so it is still a presentation test.
    renders_markdown = path == "widgets/search_markdown_highlight_test.dart"
    return builds_or_operates_widgets is not None or renders_markdown


def discover_and_validate() -> dict[str, list[str]]:
    files = sorted(
        path.relative_to(TEST_ROOT).as_posix()
        for path in TEST_ROOT.rglob("*_test.dart")
    )
    assignments: dict[str, list[str]] = {group: [] for group in CI_GROUPS}
    errors: list[str] = []

    missing_browser_tests = set(BROWSER_ONLY_TESTS) - set(files)
    if missing_browser_tests:
        errors.append(
            f"browser-only tests are missing: {sorted(missing_browser_tests)}"
        )

    unmapped_suites = set(FUNCTIONAL_SUITES) - set(FUNCTIONAL_TO_CI_GROUP)
    unknown_groups = set(FUNCTIONAL_TO_CI_GROUP.values()) - set(CI_GROUPS)
    if unmapped_suites:
        errors.append(f"functional suites missing CI groups: {sorted(unmapped_suites)}")
    if unknown_groups:
        errors.append(f"functional suites map to unknown CI groups: {sorted(unknown_groups)}")

    for path in files:
        if path in BROWSER_ONLY_TESTS:
            group = BROWSER_ONLY_TESTS[path]
            if group not in CI_GROUPS:
                errors.append(f"{path}: browser test maps to unknown CI group {group}")
            continue
        matches = [
            suite
            for suite, patterns in FUNCTIONAL_SUITES.items()
            if any(fnmatch.fnmatchcase(path, pattern) for pattern in patterns)
        ]
        if len(matches) != 1:
            errors.append(
                f"{path}: expected one functional owner, matched {matches or 'none'}"
            )
            continue
        functional_suite = matches[0]
        is_ui_test = is_feature_ui_test(path)
        if functional_suite == "chat-ai-ui" and not is_ui_test:
            group = FUNCTIONAL_TO_CI_GROUP["chat-ai-core"]
        elif (
            functional_suite != "component-integrations"
            and is_ui_test
        ):
            group = (
                FUNCTIONAL_TO_CI_GROUP["chat-ai-ui"]
                if functional_suite == "chat-ai-ui"
                else "feature-ui"
            )
        else:
            group = FUNCTIONAL_TO_CI_GROUP[functional_suite]
        if group not in assignments:
            errors.append(f"{path}: missing CI group {group}")
            continue
        assignments[group].append(path)

    if errors:
        raise ValueError("Test suite ownership must be unique and complete:\n  " + "\n  ".join(errors))
    return assignments


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", nargs="?", choices=list(CI_GROUPS))
    parser.add_argument("--list", action="store_true", dest="list_groups")
    args = parser.parse_args()

    try:
        assignments = discover_and_validate()
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1

    if args.list_groups:
        for group, files in assignments.items():
            print(f"{group}: {len(files)} test files")
        print(f"Total: {sum(map(len, assignments.values()))} test files")
        return 0

    if args.group is None:
        parser.error("provide a CI group or use --list")

    test_files = assignments[args.group]
    if not test_files:
        print(f"CI group {args.group} has no test files.", file=sys.stderr)
        return 1

    print(f"Running {args.group}: {len(test_files)} test files")
    return subprocess.run(
        ["flutter", "test", *(f"tests/{path}" for path in test_files)],
        cwd=REPO_ROOT,
        check=False,
    ).returncode


if __name__ == "__main__":
    raise SystemExit(main())
