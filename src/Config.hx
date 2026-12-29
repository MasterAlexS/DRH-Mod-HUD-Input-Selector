package mods.hud_input_selector;

import mods.api.Context;
import mods.api.Subscription;
import mods.api.settings.Choice;
import mods.api.settings.Flag;

/**
 * Declares and holds HUD Input Selector user settings in Mod API 1.7.1.
 */
class Config {
	public static final CONTROLLER_STYLE_OPTIONS:Array<{value:String, label:String}> = [
		{value: "auto", label: "Auto Detect"},
		{value: "ps5", label: "DualSense"},
		{value: "ps4", label: "DualShock 4"},
		{value: "xbox", label: "Xbox Series/One"},
		{value: "xbox360", label: "Xbox 360"},
		{value: "switch", label: "Nintendo Switch"},
		{value: "steamdeck", label: "Steam Deck"},
		{value: "ps3", label: "DualShock 3"},
		{value: "xboxone", label: "Xbox One"},
		{value: "steam", label: "Steam Controller"},
		{value: "wiiu", label: "Wii U"},
		{value: "wii", label: "Wii"},
		{value: "psvita", label: "PS Vita"},
		{value: "psmove", label: "PS Move"},
		{value: "googlestadia", label: "Google Stadia"},
		{value: "amazonluna", label: "Amazon Luna"},
		{value: "ouya", label: "Ouya"}
	];

	var buttonsUsedChoice:Choice;
	var promptModeChoice:Choice;
	var controllerStyleChoice:Choice;
	var keyboardStyleChoice:Choice;
	var mouseMoveSwitchesFlag:Flag;
	var subscriptions:Array<Subscription> = [];
	var onChanged:Bool->Void;
	var isReady:Bool = false;

	public var buttonsUsed(get, never):String;
	public var promptMode(get, never):String;
	public var controllerStyle(get, never):String;
	public var keyboardStyle(get, never):String;
	public var mouseMoveSwitches(get, never):Bool;
	public var isTextKeyboard(get, never):Bool;
	public var isDarkKeyboard(get, never):Bool;

	public function new(context:Context, onChanged:Bool->Void) {
		this.onChanged = onChanged;
		var settings = context.settings;

		buttonsUsedChoice = settings.choice(
			"hud_buttons_used",
			"Buttons Used",
			"Use primary (Default) or Alt key bindings.",
			[
				{value: "default", label: "Default"},
				{value: "alt", label: "Alt"}
			],
			"default"
		);

		promptModeChoice = settings.choice(
			"hud_prompt_mode",
			"Button Prompts",
			"Auto-detect or force Keyboard / Controller.",
			[
				{value: "auto", label: "Auto Detect"},
				{value: "kbm", label: "Keyboard"},
				{value: "controller", label: "Controller"}
			],
			"auto"
		);

		controllerStyleChoice = settings.choice(
			"hud_controller_style",
			"Controller Style",
			"Button icon style for controller prompts.",
			CONTROLLER_STYLE_OPTIONS,
			"auto"
		);

		keyboardStyleChoice = settings.choice(
			"hud_keyboard_style",
			"Keyboard Style",
			"Keyboard prompt style: Text, Dark, or Light.",
			[
				{value: "text", label: "Text"},
				{value: "kbm_dark", label: "Dark Keys"},
				{value: "kbm_light", label: "Light Keys"}
			],
			"text"
		);

		mouseMoveSwitchesFlag = settings.flag(
			"hud_mouse_move_switches",
			"Mouse Switches HUD",
			"Switch to Keyboard on mouse move (Auto Detect).",
			true
		);

		subscriptions.push(buttonsUsedChoice.onChange(function(_:String) {
			notifyChanged(false);
		}));
		subscriptions.push(promptModeChoice.onChange(function(_:String) {
			notifyChanged(true);
		}));
		subscriptions.push(controllerStyleChoice.onChange(function(_:String) {
			notifyChanged(true);
		}));
		subscriptions.push(keyboardStyleChoice.onChange(function(_:String) {
			notifyChanged(true);
		}));
		subscriptions.push(mouseMoveSwitchesFlag.onChange(function(_:Bool) {
			notifyChanged(false);
		}));
	}

	public function markReady():Void {
		isReady = true;
	}

	public function buildStateKey(resolvedDevice:String):String {
		return resolvedDevice + "|" + buttonsUsed + "|" + controllerStyle + "|" + keyboardStyle;
	}

	public function dispose():Void {
		isReady = false;
		onChanged = null;
		for (sub in subscriptions) {
			if (sub != null) {
				sub.cancel();
			}
		}
		subscriptions = [];
	}

	function notifyChanged(glyphPreferenceChanged:Bool):Void {
		if (!isReady || onChanged == null) {
			return;
		}
		onChanged(glyphPreferenceChanged);
	}

	inline function get_buttonsUsed():String {
		var val = buttonsUsedChoice != null ? buttonsUsedChoice.value : null;
		return (val != null && val != "") ? val : "default";
	}

	inline function get_promptMode():String {
		var val = promptModeChoice != null ? promptModeChoice.value : null;
		return (val != null && val != "") ? val : "auto";
	}

	inline function get_controllerStyle():String {
		var val = controllerStyleChoice != null ? controllerStyleChoice.value : null;
		return (val != null && val != "") ? val : "auto";
	}

	inline function get_keyboardStyle():String {
		var val = keyboardStyleChoice != null ? keyboardStyleChoice.value : null;
		return (val != null && val != "") ? val : "text";
	}

	inline function get_mouseMoveSwitches():Bool {
		return mouseMoveSwitchesFlag == null || mouseMoveSwitchesFlag.value;
	}

	inline function get_isTextKeyboard():Bool {
		return keyboardStyle == "text";
	}

	inline function get_isDarkKeyboard():Bool {
		return keyboardStyle != "kbm_light";
	}
}
