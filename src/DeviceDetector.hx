package mods.hud_input_selector;

import facade.DBFacade;
import openfl.Lib;
import openfl.events.Event;
import openfl.events.KeyboardEvent;
import openfl.events.MouseEvent;
import steamInput.SteamInputManager;

/**
 * Owns input device detection ("kbm" vs "controller"), keeps DRH's
 * mLastInputWasController / mControllerPromptsWereWanted synced to the resolved
 * device, and intercepts vanilla prompt-change events so vanilla HUD code never
 * fights this mod.
 */
@:access(steamInput.SteamInputManager)
class DeviceDetector {
	static inline final KBM_TO_ANALOG_COOLDOWN_MS = 250;
	static inline final ANALOG_POLL_INTERVAL_MS = 100;
	static inline final MOUSE_MOVE_THRESHOLD_SQ = 25.0;
	static inline final INTERCEPT_PRIORITY = 100000;

	static final ANALOG_ACTIONS:Array<String> = ["game_movement", "menu_movement"];

	var facade:Null<DBFacade>;
	var config:Config;
	var onDeviceChanged:Void->Void;
	var onGlyphsUpdated:Void->Void;
	var onControllerDisconnected:Void->Void;

	var lastUsedDevice:String = "kbm";
	var wasSteamInputReady:Bool = false;
	var lastMouseX:Float = -1;
	var lastMouseY:Float = -1;
	var lastPollMs:Int = 0;
	var lastKbmInputMs:Int = 0;
	var eventManagerHooked:Bool = false;
	var stageListenersHooked:Bool = false;
	var syncingGlyphsGuard:Bool = false;

	public function new(
		facade:DBFacade,
		config:Config,
		onDeviceChanged:Void->Void,
		onGlyphsUpdated:Void->Void,
		onControllerDisconnected:Void->Void
	) {
		this.facade = facade;
		this.config = config;
		this.onDeviceChanged = onDeviceChanged;
		this.onGlyphsUpdated = onGlyphsUpdated;
		this.onControllerDisconnected = onControllerDisconnected;

		var sim = facade.steamInputManager;
		wasSteamInputReady = sim != null && sim.isSteamInputReady;
		lastUsedDevice = (
			(sim != null && (sim.isRunningOnSteamDeck || sim.mLastInputWasController))
			|| (wasSteamInputReady && isAnalogControllerActive())
		) ? "controller" : "kbm";

		syncVanillaPromptState();
		hookListeners();
	}

	public function getResolvedDevice():String {
		return switch (config.promptMode) {
			case "kbm": "kbm";
			case "controller": "controller";
			default: lastUsedDevice;
		};
	}

	public function syncVanillaPromptState():Void {
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim == null) {
			return;
		}
		sim.mLastInputWasController = (getResolvedDevice() == "controller");
		sim.mControllerPromptsWereWanted = sim.wantsControllerPrompts;
	}

	public function updateFrame():Void {
		if (facade == null) {
			return;
		}
		if (!eventManagerHooked && facade.eventManager != null) {
			hookEventManager();
		}
		if (!stageListenersHooked && facade.stageRef != null) {
			hookStageEvents();
		}

		var sim = facade.steamInputManager;
		var ready = sim != null && sim.isSteamInputReady;
		if (wasSteamInputReady && !ready) {
			wasSteamInputReady = false;
			if (onControllerDisconnected != null) {
				onControllerDisconnected();
			}
			if (lastUsedDevice == "controller") {
				setDetectedDevice("kbm");
			}
		} else if (!wasSteamInputReady && ready) {
			wasSteamInputReady = true;
		}

		syncVanillaPromptState();

		if (config.promptMode != "auto" || !ready || lastUsedDevice == "controller") {
			return;
		}

		var now = Lib.getTimer();
		if (now - lastKbmInputMs >= KBM_TO_ANALOG_COOLDOWN_MS && now - lastPollMs >= ANALOG_POLL_INTERVAL_MS) {
			lastPollMs = now;
			if (isAnalogControllerActive()) {
				setDetectedDevice("controller");
			}
		}
	}

	public function dispose():Void {
		if (facade != null && facade.stageRef != null && stageListenersHooked) {
			var stage = facade.stageRef;
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, true);
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false);
			stage.removeEventListener(MouseEvent.MOUSE_DOWN, onMouseDown, true);
			stage.removeEventListener(MouseEvent.MOUSE_WHEEL, onMouseWheel, true);
			stage.removeEventListener(MouseEvent.MOUSE_MOVE, onMouseMove, false);
			stageListenersHooked = false;
		}
		if (facade != null && facade.eventManager != null && eventManagerHooked) {
			var em = facade.eventManager;
			em.removeEventListener("ControllerConnectionChangedEvent", onInterceptControllerConnectionChanged, false);
			em.removeEventListener("OnSteamInputGlyphsChanged", onInterceptSteamGlyphsChanged, false);
			em.removeEventListener("OnSteamInputButtonPressedEvent", onControllerButtonPressed, false);
			eventManagerHooked = false;
		}
		facade = null;
		onDeviceChanged = null;
		onGlyphsUpdated = null;
		onControllerDisconnected = null;
	}

	function hookListeners():Void {
		if (facade == null) {
			return;
		}
		if (facade.stageRef != null && !stageListenersHooked) {
			hookStageEvents();
		}
		if (facade.eventManager != null && !eventManagerHooked) {
			hookEventManager();
		}
	}

	function hookStageEvents():Void {
		var stage = facade.stageRef;
		if (stage == null || stageListenersHooked) {
			return;
		}
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, true, 0);
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false, 0);
		stage.addEventListener(MouseEvent.MOUSE_DOWN, onMouseDown, true, 0);
		stage.addEventListener(MouseEvent.MOUSE_WHEEL, onMouseWheel, true, 0);
		stage.addEventListener(MouseEvent.MOUSE_MOVE, onMouseMove, false, 0);
		stageListenersHooked = true;
	}

	function hookEventManager():Void {
		var em = facade.eventManager;
		if (em == null || eventManagerHooked) {
			return;
		}
		em.addEventListener("ControllerConnectionChangedEvent", onInterceptControllerConnectionChanged, false, INTERCEPT_PRIORITY);
		em.addEventListener("OnSteamInputGlyphsChanged", onInterceptSteamGlyphsChanged, false, INTERCEPT_PRIORITY);
		em.addEventListener("OnSteamInputButtonPressedEvent", onControllerButtonPressed, false, 0);
		eventManagerHooked = true;
	}

	function onInterceptControllerConnectionChanged(e:Event):Void {
		e.stopImmediatePropagation();
		syncVanillaPromptState();
	}

	function onInterceptSteamGlyphsChanged(e:Event):Void {
		e.stopImmediatePropagation();
		if (syncingGlyphsGuard) {
			return;
		}
		syncingGlyphsGuard = true;
		try {
			if (onGlyphsUpdated != null) {
				onGlyphsUpdated();
			}
		} catch (err:Dynamic) {
			brain.logger.Logger.warn("hud_input_selector: glyph update callback error: " + Std.string(err));
		}
		syncingGlyphsGuard = false;
	}

	function onKeyDown(e:KeyboardEvent):Void {
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim != null && (sim.mIsSpoofingKeyboardEvents || sim.isSteamKeyboardTyping)) {
			return;
		}
		lastKbmInputMs = Lib.getTimer();
		setDetectedDevice("kbm");
	}

	function onMouseDown(e:MouseEvent):Void {
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim != null && sim.isMouseGuarded) {
			return;
		}
		lastMouseX = e.stageX;
		lastMouseY = e.stageY;
		lastKbmInputMs = Lib.getTimer();
		setDetectedDevice("kbm");
	}

	function onMouseWheel(e:MouseEvent):Void {
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim != null && sim.isMouseGuarded) {
			return;
		}
		lastKbmInputMs = Lib.getTimer();
		setDetectedDevice("kbm");
	}

	function onMouseMove(e:MouseEvent):Void {
		if (config.promptMode != "auto" || !config.mouseMoveSwitches || lastUsedDevice == "kbm") {
			lastMouseX = e.stageX;
			lastMouseY = e.stageY;
			return;
		}
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim != null && sim.isMouseGuarded) {
			return;
		}
		if (lastMouseX < 0 || lastMouseY < 0) {
			lastMouseX = e.stageX;
			lastMouseY = e.stageY;
			return;
		}
		var dx = e.stageX - lastMouseX;
		var dy = e.stageY - lastMouseY;
		lastMouseX = e.stageX;
		lastMouseY = e.stageY;
		if ((dx * dx + dy * dy) > MOUSE_MOVE_THRESHOLD_SQ) {
			lastKbmInputMs = Lib.getTimer();
			setDetectedDevice("kbm");
		}
	}

	function onControllerButtonPressed(e:Event):Void {
		setDetectedDevice("controller");
	}

	function setDetectedDevice(device:String):Void {
		if (lastUsedDevice == device) {
			return;
		}
		lastUsedDevice = device;
		syncVanillaPromptState();
		if (config.promptMode == "auto" && onDeviceChanged != null) {
			onDeviceChanged();
		}
	}

	function isAnalogControllerActive():Bool {
		var sim = facade != null ? facade.steamInputManager : null;
		if (sim == null || !sim.isSteamInputReady) {
			return false;
		}
		for (act in ANALOG_ACTIONS) {
			var v = sim.getAnalogAction(act);
			if (v != null && v.lengthSquared > 0.16) {
				return true;
			}
		}
		return false;
	}
}
