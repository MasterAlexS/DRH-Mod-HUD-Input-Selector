package mods.hud_input_selector;

import facade.DBFacade;
import mods.api.Dictionaries;
import steamInput.LocalSteamInputGlyphs;
import steamInput.SteamInputManager;

/**
 * Resolves controller glyphs (preserving live Steam Input remappings) and keyboard keycap paths,
 * fixes missing aliases / disk filename discrepancies, and keeps SteamInputManager action maps synced.
 */
@:access(steamInput.SteamInputManager)
@:access(steamInput.LocalSteamInputGlyphs)
class GlyphCatalog {
	public static final ALL_STEAM_ACTIONS:Array<String> = [
		"attack_weapon_1",
		"attack_weapon_2",
		"attack_weapon_3",
		"use_consumable_one",
		"use_consumable_two",
		"use_dungeon_buster",
		"revive_ally",
		"hold_in_place",
		"open_options_menu",
		"menu_options",
		"toggle_menu",
		"menu_cancel",
		"toggle_chat_log",
		"menu_toggle_chat_log",
		"open_chat_keyboard",
		"chat_scroll_up",
		"chat_scroll_down",
		"menu_chat_scroll_up",
		"menu_chat_scroll_down"
	];

	static final ALIAS_MAP:Array<{alias:String, target:String}> = [
		// Ouya
		{alias: "ouyalb", target: "ouyal1"},
		{alias: "ouyarb", target: "ouyar1"},
		{alias: "ouyalt", target: "ouyal2"},
		{alias: "ouyart", target: "ouyar2"},
		{alias: "ouyaview", target: "ouyatouch"},
		// Wii
		{alias: "wiix", target: "wii1"},
		{alias: "wiiy", target: "wii2"},
		{alias: "wiilb", target: "wiic"},
		{alias: "wiirb", target: "wiiz"},
		// PS Move
		{alias: "psmovelb", target: "psmovet"},
		{alias: "psmoverb", target: "psmovemove"},
		// PS Vita disk typo + missing view alias
		{alias: "vitabumperleft", target: "vitabumpterleft"},
		// Stadia double .png.png filename on disk
		{alias: "stadiarightstick", target: "stadiarightstickpng"},
		{alias: "stadiarightstickclick", target: "stadiarightstickpng"},
		// Xbox One View
		{alias: "xboxoneview", target: "xboxonewindows"},
		// Steam Deck View
		{alias: "steamdeckview", target: "steamdeckinventory"},
		// Steam Controller trackpad D-pad
		{alias: "steamdpadleft", target: "steamlefttrackleft"},
		{alias: "steamdpadright", target: "steamlefttrackright"},
		{alias: "steamdpadup", target: "steamlefttrackup"},
		{alias: "steamdpaddown", target: "steamlefttrackdown"},
		{alias: "steamdpad", target: "steamlefttrack"},
		{alias: "steamleftstick", target: "steamstick"},
		{alias: "steamrightstick", target: "steamrighttrack"}
	];

	var aliasesInjected:Bool = false;
	var originalSteamPaths:Map<String, String> = new Map();
	var capturedControls:Map<String, String> = new Map();

	public function new() {}

	public static function getDefaultVdfControl(action:String):String {
		return switch (action) {
			case "attack_weapon_1": "A";
			case "attack_weapon_2": "X";
			case "attack_weapon_3": "B";
			case "use_consumable_one": "Dpad_Left";
			case "use_consumable_two": "Dpad_Right";
			case "use_dungeon_buster": "RB";
			case "revive_ally": "Y";
			case "hold_in_place": "LB";
			case "open_options_menu", "menu_options": "View";
			case "toggle_menu": "Menu";
			case "menu_cancel": "B";
			case "toggle_chat_log", "menu_toggle_chat_log": "Dpad_Up";
			case "open_chat_keyboard": "Dpad_Down";
			case "chat_scroll_up", "menu_chat_scroll_up": "LB";
			case "chat_scroll_down", "menu_chat_scroll_down": "RB";
			default: "A";
		};
	}

	public function ensureIndexed(facade:Null<DBFacade>):Null<LocalSteamInputGlyphs> {
		if (facade == null || facade.steamInputManager == null) {
			return null;
		}
		var lg = facade.steamInputManager.mLocalGlyphs;
		if (lg == null) {
			return null;
		}
		lg.ensureGlyphIndexIsLoaded();
		if (!aliasesInjected && lg.mGlyphPathsByName != null) {
			injectAliases(lg.mGlyphPathsByName);
		}
		return lg;
	}

	public function clearLiveSteamPaths():Void {
		originalSteamPaths = new Map();
		capturedControls = new Map();
	}

	public function captureLiveSteamPaths(facade:Null<DBFacade>):Bool {
		if (facade == null || facade.steamInputManager == null || !facade.steamInputManager.isSteamInputReady) {
			return false;
		}
		var sim = facade.steamInputManager;
		var dict = sim.mInputActionNameToControllerGlyphFilePath;
		if (dict == null) {
			return false;
		}
		var lg = ensureIndexed(facade);
		var changed = false;
		for (action in ALL_STEAM_ACTIONS) {
			var current:Dynamic = Dictionaries.get(dict, action);
			if (current == null || !Std.isOfType(current, String)) {
				continue;
			}
			var currentStr:String = cast current;
			if (currentStr == "" || currentStr == "error1") {
				continue;
			}
			if (originalSteamPaths.get(action) != currentStr) {
				originalSteamPaths.set(action, currentStr);
				var ctrl = extractControlName(lg, currentStr);
				if (ctrl != "") {
					capturedControls.set(action, ctrl);
				}
				changed = true;
			}
		}
		return changed;
	}

	public function resolveActionPath(facade:Null<DBFacade>, config:Config, resolvedDevice:String, action:String):String {
		var lg = ensureIndexed(facade);
		if (resolvedDevice == "kbm") {
			if (config.isTextKeyboard) {
				return "";
			}
			var keyCode = BindingResolver.getActionKeyCode(facade, action, config.buttonsUsed);
			return resolveKeyboardKeyPath(lg, keyCode, config.isDarkKeyboard);
		}

		var sim = facade != null ? facade.steamInputManager : null;
		var connected = sim != null && sim.isSteamInputReady;
		if (config.controllerStyle == "auto") {
			if (connected) {
				var orig = originalSteamPaths.get(action);
				if (orig != null && orig != "" && orig != "error1") {
					return orig;
				}
			}
			return resolveControllerPath(lg, detectControllerStyle(facade), getEffectiveControl(action));
		}

		return resolveControllerPath(lg, config.controllerStyle, getEffectiveControl(action));
	}

	public function detectControllerStyle(facade:Null<DBFacade>):String {
		if (facade != null && facade.steamInputManager != null) {
			var pref = facade.steamInputManager.getControllerGlyphPreference();
			if (pref != null && pref != "") {
				return pref;
			}
		}
		return "Xbox 360";
	}

	public function getEffectiveControl(action:String):String {
		var captured = capturedControls.get(action);
		return (captured != null && captured != "") ? captured : getDefaultVdfControl(action);
	}

	public function resolveKeyboardKeyPath(lg:Null<LocalSteamInputGlyphs>, keyCode:Int, isDark:Bool):String {
		var candidate = getCandidateForKeyCode(keyCode, isDark);
		if (candidate == "") {
			return "";
		}
		if (lg != null && lg.mGlyphPathsByName != null) {
			var clean = normalizeGlyphKey(candidate);
			var found = lookupGlyphDict(lg.mGlyphPathsByName, clean, candidate);
			if (found != "") {
				return found;
			}
		}
		return "./Resources/Glyphs/Keyboard & Mouse/" + (isDark ? "Dark/" : "Light/") + candidate + ".png";
	}

	public function resolveControllerPath(lg:Null<LocalSteamInputGlyphs>, stylePref:String, ctrl:String):String {
		var candidates = getStyleCandidates(stylePref, ctrl);
		if (lg != null && lg.mGlyphPathsByName != null) {
			for (cand in candidates) {
				var clean = normalizeGlyphKey(cand);
				var found = lookupGlyphDict(lg.mGlyphPathsByName, clean, cand);
				if (found != "") {
					return found;
				}
			}
		}
		return getFallbackControllerPath(stylePref, ctrl);
	}

	public static function getCandidateForKeyCode(code:Int, isDark:Bool):String {
		if (code <= 0) {
			return "";
		}
		var suffix = isDark ? "Dark" : "Light";
		if (code >= 65 && code <= 90) {
			return String.fromCharCode(code).toUpperCase() + "_Key_" + suffix;
		}
		if (code >= 48 && code <= 57) {
			return String.fromCharCode(code) + "_Key_" + suffix;
		}
		if (code >= 96 && code <= 105) {
			return Std.string(code - 96) + "_Key_" + suffix;
		}
		if (code >= 112 && code <= 123) {
			return "F" + (code - 112 + 1) + "_Key_" + suffix;
		}
		return switch (code) {
			case 32: "Space_Key_" + suffix;
			case 27: "Esc_Key_" + suffix;
			case 13, 108: "Enter_Key_" + suffix;
			case 16: "Shift_Key_" + suffix;
			case 17: "Ctrl_Key_" + suffix;
			case 18: "Alt_Key_" + suffix;
			case 9: "Tab_Key_" + suffix;
			case 8: "Backspace_Key_" + suffix;
			case 20: "Caps_Lock_Key_" + suffix;
			case 44: "Print_Screen_Key_" + suffix;
			case 91, 92: "Win_Key_" + suffix;
			case 144: "Num_Lock_Key_" + suffix;
			case 37: "Arrow_Left_Key_" + suffix;
			case 38: "Arrow_Up_Key_" + suffix;
			case 39: "Arrow_Right_Key_" + suffix;
			case 40: "Arrow_Down_Key_" + suffix;
			case 45: "Insert_Key_" + suffix;
			case 46: "Del_Key_" + suffix;
			case 36: "Home_Key_" + suffix;
			case 35: "End_Key_" + suffix;
			case 33: "Page_Up_Key_" + suffix;
			case 34: "Page_Down_Key_" + suffix;
			case 106: "Asterisk_Key_" + suffix;
			case 186: "Semicolon_Key_" + suffix;
			case 187, 107: "Plus_Key_" + suffix;
			case 188: "Mark_Left_Key_" + suffix;
			case 189, 109: "Minus_Key_" + suffix;
			case 190, 110: "Mark_Right_Key_" + suffix;
			case 191, 111: "Slash_Key_" + suffix;
			case 192: "Tilda_Key_" + suffix;
			case 219: "Bracket_Left_Key_" + suffix;
			case 221: "Bracket_Right_Key_" + suffix;
			case 222: "Quote_Key_" + suffix;
			default: "";
		};
	}

	public static function toPreferenceStyleName(styleId:String):String {
		return switch (styleId != null ? styleId.toLowerCase() : "") {
			case "ps5", "dualsense": "PS5";
			case "ps4", "dualshock 4": "PS4";
			case "ps3", "dualshock 3": "PS3";
			case "psvita", "ps vita": "PS Vita";
			case "psmove", "ps move": "PS Move";
			case "xbox", "xboxseries", "xboxseriesx", "xbox series x", "xbox series": "Xbox Series X";
			case "xboxone", "xbox one": "Xbox One";
			case "xbox360", "xbox 360": "Xbox 360";
			case "switch", "nintendo switch": "Switch";
			case "steamdeck", "steam deck": "Steam Deck";
			case "steam", "steam controller": "Steam";
			case "wiiu", "wii u": "WiiU";
			case "wii": "Wii";
			case "googlestadia", "google stadia", "stadia": "Google Stadia";
			case "amazonluna", "amazon luna", "luna": "Amazon Luna";
			case "ouya": "Ouya";
			default: "Xbox 360";
		};
	}

	public static function getStyleCandidates(pref:String, ctrl:String):Array<String> {
		var list:Array<String> = [];
		var normPref = toPreferenceStyleName(pref);
		switch (normPref) {
			case "PS5":
				if (ctrl == "Menu") list.push("PS5_Options");
				if (ctrl == "View") list.push("PS5_Share");
				if (ctrl == "X") list.push("PS5_Square");
				if (ctrl == "Y") list.push("PS5_Triangle");
				if (ctrl == "B") list.push("PS5_Circle");
				if (ctrl == "A") list.push("PS5_Cross");
				if (ctrl == "LB") list.push("PS5_L1");
				if (ctrl == "RB") list.push("PS5_R1");
				if (ctrl == "LT") list.push("PS5_L2");
				if (ctrl == "RT") list.push("PS5_R2");
				list.push("PS5_" + ctrl);
			case "PS4":
				if (ctrl == "Menu") list.push("PS4_Options");
				if (ctrl == "View") list.push("PS4_Share");
				if (ctrl == "X") list.push("PS4_Square");
				if (ctrl == "Y") list.push("PS4_Triangle");
				if (ctrl == "B") list.push("PS4_Circle");
				if (ctrl == "A") list.push("PS4_Cross");
				if (ctrl == "LB") list.push("PS4_L1");
				if (ctrl == "RB") list.push("PS4_R1");
				if (ctrl == "LT") list.push("PS4_L2");
				if (ctrl == "RT") list.push("PS4_R2");
				list.push("PS4_" + ctrl);
			case "PS3":
				if (ctrl == "Menu") list.push("PS3_Start");
				if (ctrl == "View") list.push("PS3_Select");
				if (ctrl == "X") list.push("PS3_Square");
				if (ctrl == "Y") list.push("PS3_Triangle");
				if (ctrl == "B") list.push("PS3_Circle");
				if (ctrl == "A") list.push("PS3_Cross");
				if (ctrl == "LB") list.push("PS3_L1");
				if (ctrl == "RB") list.push("PS3_R1");
				if (ctrl == "LT") list.push("PS3_L2");
				if (ctrl == "RT") list.push("PS3_R2");
				list.push("PS3_" + ctrl);
			case "PS Vita":
				if (ctrl == "Menu") list.push("Vita_Start");
				if (ctrl == "View") list.push("Vita_Select");
				if (ctrl == "X") list.push("Vita_Square");
				if (ctrl == "Y") list.push("Vita_Triangle");
				if (ctrl == "B") list.push("Vita_Circle");
				if (ctrl == "A") list.push("Vita_Cross");
				if (ctrl == "LB") {
					list.push("Vita_Bumpter_Left");
					list.push("Vita_Bumper_Left");
				}
				if (ctrl == "RB") list.push("Vita_Bumper_Right");
				if (ctrl == "LT" || ctrl == "RT") list.push("Vita_Touch_Pad");
				list.push("Vita_" + ctrl);
			case "PS Move":
				if (ctrl == "Menu") list.push("PSMove_Start");
				if (ctrl == "View") list.push("PSMove_Select");
				if (ctrl == "X") list.push("PSMove_Square");
				if (ctrl == "Y") list.push("PSMove_Triangle");
				if (ctrl == "B") list.push("PSMove_Circle");
				if (ctrl == "A") list.push("PSMove_Cross");
				if (ctrl == "LB") {
					list.push("PSMove_T");
					list.push("PSMove_LT");
				}
				if (ctrl == "RB") {
					list.push("PSMove_Move");
					list.push("PSMove_RT");
				}
				if (ctrl == "Dpad_Left") list.push("PS3_Dpad_Left");
				if (ctrl == "Dpad_Right") list.push("PS3_Dpad_Right");
				if (ctrl == "Dpad_Up") list.push("PS3_Dpad_Up");
				if (ctrl == "Dpad_Down") list.push("PS3_Dpad_Down");
				if (ctrl == "Dpad") list.push("PS3_Dpad");
				list.push("PSMove_" + ctrl);
			case "Xbox Series X":
				if (ctrl == "Menu") list.push("XboxSeriesX_Menu");
				if (ctrl == "View") list.push("XboxSeriesX_View");
				list.push("XboxSeriesX_" + ctrl);
			case "Xbox One":
				if (ctrl == "Menu") list.push("XboxOne_Menu");
				if (ctrl == "View") {
					list.push("XboxOne_Windows");
					list.push("XboxSeriesX_View");
				}
				list.push("XboxOne_" + ctrl);
			case "Xbox 360":
				if (ctrl == "Menu") list.push("360_Start");
				if (ctrl == "View") list.push("360_Back");
				list.push("360_" + ctrl);
			case "Switch":
				if (ctrl == "Menu") list.push("Switch_Plus");
				if (ctrl == "View") list.push("Switch_Minus");
				list.push("Switch_" + ctrl);
			case "Steam Deck":
				if (ctrl == "Menu") list.push("SteamDeck_Menu");
				if (ctrl == "View") {
					list.push("SteamDeck_Inventory");
					list.push("SteamDeck_Dots");
				}
				if (ctrl == "LB") list.push("SteamDeck_L1");
				if (ctrl == "RB") list.push("SteamDeck_R1");
				if (ctrl == "LT") list.push("SteamDeck_L2");
				if (ctrl == "RT") list.push("SteamDeck_R2");
				list.push("SteamDeck_" + ctrl);
			case "Steam":
				if (ctrl == "Menu") list.push("Steam_Start");
				if (ctrl == "View") list.push("Steam_Back");
				if (ctrl == "Dpad_Left") list.push("Steam_Left_Track_Left");
				if (ctrl == "Dpad_Right") list.push("Steam_Left_Track_Right");
				if (ctrl == "Dpad_Up") list.push("Steam_Left_Track_Up");
				if (ctrl == "Dpad_Down") list.push("Steam_Left_Track_Down");
				if (ctrl == "Dpad") list.push("Steam_Left_Track");
				if (ctrl == "Left_Stick") list.push("Steam_Stick");
				if (ctrl == "Right_Stick") list.push("Steam_Right_Track");
				list.push("Steam_" + ctrl);
			case "WiiU":
				if (ctrl == "Menu") list.push("WiiU_Plus");
				if (ctrl == "View") list.push("WiiU_Minus");
				if (ctrl == "LB") list.push("WiiU_L");
				if (ctrl == "RB") list.push("WiiU_R");
				if (ctrl == "LT") list.push("WiiU_ZL");
				if (ctrl == "RT") list.push("WiiU_ZR");
				list.push("WiiU_" + ctrl);
			case "Wii":
				if (ctrl == "Menu") list.push("Wii_Plus");
				if (ctrl == "View") list.push("Wii_Minus");
				if (ctrl == "A") list.push("Wii_A");
				if (ctrl == "B") list.push("Wii_B");
				if (ctrl == "X") {
					list.push("Wii_1");
					list.push("Wii_C");
				}
				if (ctrl == "Y") {
					list.push("Wii_2");
					list.push("Wii_Z");
				}
				if (ctrl == "LB") list.push("Wii_C");
				if (ctrl == "RB") list.push("Wii_Z");
				if (ctrl == "LT") list.push("Wii_B");
				if (ctrl == "RT") list.push("Wii_Z");
				list.push("Wii_" + ctrl);
			case "Google Stadia":
				if (ctrl == "Menu") list.push("Stadia_Menu");
				if (ctrl == "View") list.push("Stadia_Select");
				if (ctrl == "LB") list.push("Stadia_L1");
				if (ctrl == "RB") list.push("Stadia_R1");
				if (ctrl == "LT") list.push("Stadia_L2");
				if (ctrl == "RT") list.push("Stadia_R2");
				if (ctrl == "Right_Stick" || ctrl == "Right_Stick_Click") {
					list.push("Stadia_Right_Stick_png");
					list.push("stadiarightstickpng");
				}
				list.push("Stadia_" + ctrl);
			case "Amazon Luna":
				if (ctrl == "Menu") list.push("Luna_Menu");
				if (ctrl == "View") list.push("Luna_Circle");
				list.push("Luna_" + ctrl);
			case "Ouya":
				if (ctrl == "Menu") list.push("Ouya_Menu");
				if (ctrl == "View") list.push("Ouya_Touch");
				if (ctrl == "A") list.push("Ouya_O");
				if (ctrl == "B") list.push("Ouya_A");
				if (ctrl == "X") list.push("Ouya_U");
				if (ctrl == "Y") list.push("Ouya_Y");
				if (ctrl == "LB") list.push("Ouya_L1");
				if (ctrl == "RB") list.push("Ouya_R1");
				if (ctrl == "LT") list.push("Ouya_L2");
				if (ctrl == "RT") list.push("Ouya_R2");
				list.push("Ouya_" + ctrl);
		}

		if (ctrl == "Menu") list.push("XboxSeriesX_Menu");
		if (ctrl == "View") list.push("XboxSeriesX_View");
		list.push("XboxSeriesX_" + ctrl);
		return list;
	}

	public static function getFallbackControllerPath(pref:String, ctrl:String):String {
		var norm = toPreferenceStyleName(pref);
		return switch (norm) {
			case "PS5":
				switch (ctrl) {
					case "A": "./Resources/Glyphs/PS5/PS5_Cross.png";
					case "B": "./Resources/Glyphs/PS5/PS5_Circle.png";
					case "X": "./Resources/Glyphs/PS5/PS5_Square.png";
					case "Y": "./Resources/Glyphs/PS5/PS5_Triangle.png";
					case "LB": "./Resources/Glyphs/PS5/PS5_L1.png";
					case "RB": "./Resources/Glyphs/PS5/PS5_R1.png";
					case "LT": "./Resources/Glyphs/PS5/PS5_L2.png";
					case "RT": "./Resources/Glyphs/PS5/PS5_R2.png";
					case "Menu": "./Resources/Glyphs/PS5/PS5_Options.png";
					case "View": "./Resources/Glyphs/PS5/PS5_Share.png";
					default: "./Resources/Glyphs/PS5/PS5_" + ctrl + ".png";
				};
			case "PS4":
				switch (ctrl) {
					case "A": "./Resources/Glyphs/Others/PS4/PS4_Cross.png";
					case "B": "./Resources/Glyphs/Others/PS4/PS4_Circle.png";
					case "X": "./Resources/Glyphs/Others/PS4/PS4_Square.png";
					case "Y": "./Resources/Glyphs/Others/PS4/PS4_Triangle.png";
					case "LB": "./Resources/Glyphs/Others/PS4/PS4_L1.png";
					case "RB": "./Resources/Glyphs/Others/PS4/PS4_R1.png";
					case "LT": "./Resources/Glyphs/Others/PS4/PS4_L2.png";
					case "RT": "./Resources/Glyphs/Others/PS4/PS4_R2.png";
					case "Menu": "./Resources/Glyphs/Others/PS4/PS4_Options.png";
					case "View": "./Resources/Glyphs/Others/PS4/PS4_Share.png";
					default: "./Resources/Glyphs/Others/PS4/PS4_" + ctrl + ".png";
				};
			case "PS3":
				switch (ctrl) {
					case "A": "./Resources/Glyphs/Others/PS3/PS3_Cross.png";
					case "B": "./Resources/Glyphs/Others/PS3/PS3_Circle.png";
					case "X": "./Resources/Glyphs/Others/PS3/PS3_Square.png";
					case "Y": "./Resources/Glyphs/Others/PS3/PS3_Triangle.png";
					case "LB": "./Resources/Glyphs/Others/PS3/PS3_L1.png";
					case "RB": "./Resources/Glyphs/Others/PS3/PS3_R1.png";
					case "LT": "./Resources/Glyphs/Others/PS3/PS3_L2.png";
					case "RT": "./Resources/Glyphs/Others/PS3/PS3_R2.png";
					case "Menu": "./Resources/Glyphs/Others/PS3/PS3_Start.png";
					case "View": "./Resources/Glyphs/Others/PS3/PS3_Select.png";
					default: "./Resources/Glyphs/Others/PS3/PS3_" + ctrl + ".png";
				};
			case "Xbox Series X":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Xbox Series/XboxSeriesX_Menu.png";
					case "View": "./Resources/Glyphs/Xbox Series/XboxSeriesX_View.png";
					default: "./Resources/Glyphs/Xbox Series/XboxSeriesX_" + ctrl + ".png";
				};
			case "Xbox One":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Xbox One/XboxOne_Menu.png";
					case "View": "./Resources/Glyphs/Others/Xbox One/XboxOne_Windows.png";
					default: "./Resources/Glyphs/Others/Xbox One/XboxOne_" + ctrl + ".png";
				};
			case "Switch":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Switch/Switch_Plus.png";
					case "View": "./Resources/Glyphs/Switch/Switch_Minus.png";
					default: "./Resources/Glyphs/Switch/Switch_" + ctrl + ".png";
				};
			case "Steam Deck":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Steam Deck/SteamDeck_Menu.png";
					case "View": "./Resources/Glyphs/Steam Deck/SteamDeck_Inventory.png";
					case "LB": "./Resources/Glyphs/Steam Deck/SteamDeck_L1.png";
					case "RB": "./Resources/Glyphs/Steam Deck/SteamDeck_R1.png";
					case "LT": "./Resources/Glyphs/Steam Deck/SteamDeck_L2.png";
					case "RT": "./Resources/Glyphs/Steam Deck/SteamDeck_R2.png";
					default: "./Resources/Glyphs/Steam Deck/SteamDeck_" + ctrl + ".png";
				};
			case "Steam":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Steam/Steam_Start.png";
					case "View": "./Resources/Glyphs/Others/Steam/Steam_Back.png";
					case "Dpad_Left": "./Resources/Glyphs/Others/Steam/Steam_Left_Track_Left.png";
					case "Dpad_Right": "./Resources/Glyphs/Others/Steam/Steam_Left_Track_Right.png";
					case "Dpad_Up": "./Resources/Glyphs/Others/Steam/Steam_Left_Track_Up.png";
					case "Dpad_Down": "./Resources/Glyphs/Others/Steam/Steam_Left_Track_Down.png";
					case "Dpad": "./Resources/Glyphs/Others/Steam/Steam_Left_Track.png";
					default: "./Resources/Glyphs/Others/Steam/Steam_" + ctrl + ".png";
				};
			case "WiiU":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/WiiU/WiiU_Plus.png";
					case "View": "./Resources/Glyphs/Others/WiiU/WiiU_Minus.png";
					case "LB": "./Resources/Glyphs/Others/WiiU/WiiU_L.png";
					case "RB": "./Resources/Glyphs/Others/WiiU/WiiU_R.png";
					case "LT": "./Resources/Glyphs/Others/WiiU/WiiU_ZL.png";
					case "RT": "./Resources/Glyphs/Others/WiiU/WiiU_ZR.png";
					default: "./Resources/Glyphs/Others/WiiU/WiiU_" + ctrl + ".png";
				};
			case "Wii":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Wii/Wii_Plus.png";
					case "View": "./Resources/Glyphs/Others/Wii/Wii_Minus.png";
					case "X": "./Resources/Glyphs/Others/Wii/Wii_1.png";
					case "Y": "./Resources/Glyphs/Others/Wii/Wii_2.png";
					case "LB": "./Resources/Glyphs/Others/Wii/Wii_C.png";
					case "RB": "./Resources/Glyphs/Others/Wii/Wii_Z.png";
					case "LT": "./Resources/Glyphs/Others/Wii/Wii_B.png";
					case "RT": "./Resources/Glyphs/Others/Wii/Wii_Z.png";
					default: "./Resources/Glyphs/Others/Wii/Wii_" + ctrl + ".png";
				};
			case "PS Vita":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/PS Vita/Vita_Start.png";
					case "View": "./Resources/Glyphs/Others/PS Vita/Vita_Select.png";
					case "A": "./Resources/Glyphs/Others/PS Vita/Vita_Cross.png";
					case "B": "./Resources/Glyphs/Others/PS Vita/Vita_Circle.png";
					case "X": "./Resources/Glyphs/Others/PS Vita/Vita_Square.png";
					case "Y": "./Resources/Glyphs/Others/PS Vita/Vita_Triangle.png";
					case "LB": "./Resources/Glyphs/Others/PS Vita/Vita_Bumpter_Left.png";
					case "RB": "./Resources/Glyphs/Others/PS Vita/Vita_Bumper_Right.png";
					case "LT", "RT": "./Resources/Glyphs/Others/PS Vita/Vita_Touch_Pad.png";
					default: "./Resources/Glyphs/Others/PS Vita/Vita_" + ctrl + ".png";
				};
			case "PS Move":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/PS Move/PSMove_Start.png";
					case "View": "./Resources/Glyphs/Others/PS Move/PSMove_Select.png";
					case "A": "./Resources/Glyphs/Others/PS Move/PSMove_Cross.png";
					case "B": "./Resources/Glyphs/Others/PS Move/PSMove_Circle.png";
					case "X": "./Resources/Glyphs/Others/PS Move/PSMove_Square.png";
					case "Y": "./Resources/Glyphs/Others/PS Move/PSMove_Triangle.png";
					case "LB": "./Resources/Glyphs/Others/PS Move/PSMove_T.png";
					case "RB": "./Resources/Glyphs/Others/PS Move/PSMove_Move.png";
					case "LT": "./Resources/Glyphs/Others/PS Move/PSMove_LT.png";
					case "RT": "./Resources/Glyphs/Others/PS Move/PSMove_RT.png";
					case "Dpad_Left", "Dpad_Right", "Dpad_Up", "Dpad_Down", "Dpad":
						"./Resources/Glyphs/Others/PS3/PS3_" + ctrl + ".png";
					default: "./Resources/Glyphs/Others/PS Move/PSMove_" + ctrl + ".png";
				};
			case "Google Stadia":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Google Stadia/Stadia_Menu.png";
					case "View": "./Resources/Glyphs/Others/Google Stadia/Stadia_Select.png";
					case "LB": "./Resources/Glyphs/Others/Google Stadia/Stadia_L1.png";
					case "RB": "./Resources/Glyphs/Others/Google Stadia/Stadia_R1.png";
					case "LT": "./Resources/Glyphs/Others/Google Stadia/Stadia_L2.png";
					case "RT": "./Resources/Glyphs/Others/Google Stadia/Stadia_R2.png";
					case "Right_Stick", "Right_Stick_Click":
						"./Resources/Glyphs/Others/Google Stadia/Stadia_Right_Stick.png.png";
					default: "./Resources/Glyphs/Others/Google Stadia/Stadia_" + ctrl + ".png";
				};
			case "Amazon Luna":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Amazon Luna/Luna_Menu.png";
					case "View": "./Resources/Glyphs/Others/Amazon Luna/Luna_Circle.png";
					default: "./Resources/Glyphs/Others/Amazon Luna/Luna_" + ctrl + ".png";
				};
			case "Ouya":
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Ouya/Ouya_Menu.png";
					case "View": "./Resources/Glyphs/Others/Ouya/Ouya_Touch.png";
					case "A": "./Resources/Glyphs/Others/Ouya/Ouya_O.png";
					case "B": "./Resources/Glyphs/Others/Ouya/Ouya_A.png";
					case "X": "./Resources/Glyphs/Others/Ouya/Ouya_U.png";
					case "Y": "./Resources/Glyphs/Others/Ouya/Ouya_Y.png";
					case "LB": "./Resources/Glyphs/Others/Ouya/Ouya_L1.png";
					case "RB": "./Resources/Glyphs/Others/Ouya/Ouya_R1.png";
					case "LT": "./Resources/Glyphs/Others/Ouya/Ouya_L2.png";
					case "RT": "./Resources/Glyphs/Others/Ouya/Ouya_R2.png";
					default: "./Resources/Glyphs/Others/Ouya/Ouya_" + ctrl + ".png";
				};
			default: // Xbox 360
				switch (ctrl) {
					case "Menu": "./Resources/Glyphs/Others/Xbox 360/360_Start.png";
					case "View": "./Resources/Glyphs/Others/Xbox 360/360_Back.png";
					default: "./Resources/Glyphs/Others/Xbox 360/360_" + ctrl + ".png";
				};
		};
	}

	function injectAliases(dict:Dynamic):Void {
		for (pair in ALIAS_MAP) {
			var targetVal:Dynamic = Dictionaries.get(dict, pair.target);
			if (targetVal != null && Dictionaries.get(dict, pair.alias) == null) {
				Dictionaries.set(dict, pair.alias, targetVal);
			}
		}
		aliasesInjected = true;
	}

	function extractControlName(lg:Null<LocalSteamInputGlyphs>, path:String):String {
		if (path == null || path == "" || path == "error1") {
			return "";
		}
		if (lg != null) {
			var res = lg.getControlFromSteamGlyphPath(path);
			if (res != null && res != "") {
				return res;
			}
		}
		return "";
	}

	static function lookupGlyphDict(dict:Dynamic, clean:String, raw:String):String {
		var val:Dynamic = Dictionaries.get(dict, clean);
		if (val != null && Std.isOfType(val, String)) {
			return cast val;
		}
		val = Dictionaries.get(dict, raw);
		if (val != null && Std.isOfType(val, String)) {
			return cast val;
		}
		return "";
	}

	static inline function normalizeGlyphKey(name:String):String {
		return name == null ? "" : ~/[^a-z0-9]/g.replace(name.toLowerCase(), "");
	}
}
