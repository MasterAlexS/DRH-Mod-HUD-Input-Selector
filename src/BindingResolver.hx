package mods.hud_input_selector;

import facade.DBFacade;
import input.keyBindings.KeyBindings;
import input.keyBindings.KeyNames;

/**
 * Resolves live keyboard bindings (Primary / Alt) and display names from DRH KeyBindings.
 */
class BindingResolver {
	static final SIGNATURE_ACTIONS:Array<String> = [
		"attack_weapon_1",
		"attack_weapon_2",
		"attack_weapon_3",
		"use_consumable_one",
		"use_consumable_two",
		"use_dungeon_buster",
		"revive_ally",
		"open_options_menu",
		"toggle_chat_log",
		"hold_in_place"
	];

	public static function toKeyBindingAction(action:String):Null<String> {
		return switch (action) {
			case "attack_weapon_1", "attackWeapon1": "attackWeapon1";
			case "attack_weapon_2", "attackWeapon2": "attackWeapon2";
			case "attack_weapon_3", "attackWeapon3": "attackWeapon3";
			case "use_consumable_one", "useConsumable1": "useConsumable1";
			case "use_consumable_two", "useConsumable2": "useConsumable2";
			case "use_dungeon_buster", "useDungeonBuster": "useDungeonBuster";
			case "revive_ally", "reviveAlly": "reviveAlly";
			case "open_options_menu", "menu_options", "openOptionsMenu": "openOptionsMenu";
			case "toggle_chat_log", "menu_toggle_chat_log", "toggleChatLog": "toggleChatLog";
			case "hold_in_place", "holdInPlace": "holdInPlace";
			default: null;
		};
	}

	public static function getDefaultKeyCode(action:String):Int {
		return switch (action) {
			case "attack_weapon_1", "attackWeapon1": 74;
			case "attack_weapon_2", "attackWeapon2": 75;
			case "attack_weapon_3", "attackWeapon3": 76;
			case "use_consumable_one", "useConsumable1": 49;
			case "use_consumable_two", "useConsumable2": 50;
			case "use_dungeon_buster", "useDungeonBuster": 66;
			case "revive_ally", "reviveAlly": 32;
			case "open_options_menu", "menu_options", "openOptionsMenu": 79;
			case "toggle_menu", "menu_cancel": 27;
			case "toggle_chat_log", "menu_toggle_chat_log", "toggleChatLog": 220;
			case "open_chat_keyboard": 13;
			case "hold_in_place", "holdInPlace": 16;
			case "chat_scroll_up", "menu_chat_scroll_up": 33;
			case "chat_scroll_down", "menu_chat_scroll_down": 34;
			default: 0;
		};
	}

	public static function getActionKeyCode(facade:Null<DBFacade>, action:String, buttonsUsed:String):Int {
		switch (action) {
			case "toggle_menu", "menu_cancel":
				return 27;
			case "open_chat_keyboard":
				return 13;
			case "chat_scroll_up", "menu_chat_scroll_up":
				return 33;
			case "chat_scroll_down", "menu_chat_scroll_down":
				return 34;
			default:
		}

		var kbName = toKeyBindingAction(action);
		var kb:KeyBindings = facade != null ? facade.keyBindings : null;
		if (kb != null && kbName != null) {
			var primary = kb.getPrimary(kbName);
			var alt = kb.getAlternate(kbName);
			if (buttonsUsed == "alt") {
				return alt != 0 ? alt : primary;
			}
			return primary != 0 ? primary : alt;
		}
		return getDefaultKeyCode(action);
	}

	public static function formatKeyCode(code:Int):String {
		if (code <= 0) {
			return "";
		}
		return switch (code) {
			case 44: "PRT SC";
			case 91, 92: "WIN";
			case 144: "NUM LOCK";
			default: KeyNames.displayName(code);
		};
	}

	public static function getActionDisplayName(facade:Null<DBFacade>, action:String, buttonsUsed:String):String {
		return formatKeyCode(getActionKeyCode(facade, action, buttonsUsed));
	}

	public static function getSignature(facade:Null<DBFacade>, buttonsUsed:String):String {
		var parts:Array<String> = [];
		for (act in SIGNATURE_ACTIONS) {
			parts.push(Std.string(getActionKeyCode(facade, act, buttonsUsed)));
		}
		return buttonsUsed + ":" + parts.join(",");
	}
}
