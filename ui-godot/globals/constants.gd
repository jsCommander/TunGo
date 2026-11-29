class_name Constants extends RefCounted

# --- Enums ---

enum ThemeMode { SYSTEM, LIGHT, DARK }
enum ConnectionState { DISCONNECTED, CONNECTING, CONNECTED, RECONNECTING, DISCONNECTING, ERROR }
enum Page { HOME, PROFILES, SETTINGS, LOGS, ABOUT }
enum Transport { WSS }
enum Layout { PHONE, TABLET, DESKTOP }

# --- Constants ---

const VERSION: String = "0.2.1"
const UI_SCALES: Array[float] = [1.0, 1.25, 1.5]
const PHONE_WIDTH: float = 600.0
const DESKTOP_WIDTH: float = 1000.0
const SESSION_ROW_WIDTH: float = 640.0
const METRICS_ROW_WIDTH: float = 360.0
const APPEARANCE_ROW_WIDTH: float = 480.0
const MASCOT_MAX_HEIGHT: float = 260.0
const THEME_MODES: Array[String] = ["system", "light", "dark"]
const STATES: Array[String] = ["disconnected", "connecting", "connected", "reconnecting", "disconnecting", "error"]
