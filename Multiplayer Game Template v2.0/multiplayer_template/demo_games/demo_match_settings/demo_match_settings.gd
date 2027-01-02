class_name DemoMatchSettings
extends MatchSettingsPanel

##The demo games' one match setting: the color of the background.

const KEY : String = "background_color"
const COLORS : Dictionary = {"Default": "", "Red": "#a04848", "Green": "#4a8c5a", "Blue": "#3f6fb5", "Gold": "#b8923a", "Black": "#202028"}

@onready var _option : OptionButton = $BackgroundColor
@onready var _preview : ColorRect = $Preview


func _ready() -> void:
	for color_name : String in COLORS:
		_option.add_item(color_name)
	_option.item_selected.connect(_on_item_selected)


func show_settings(settings : Dictionary, editable : bool) -> void:
	var index : int = maxi(0, COLORS.values().find(str(settings.get(KEY, ""))))
	_option.select(index)
	_option.disabled = not editable
	_preview.visible = index > 0
	_preview.color = get_background_color(settings, Color.WHITE)


func _on_item_selected(index : int) -> void:
	settings_chosen.emit({KEY: COLORS.values()[index]})


##For the game: the chosen color, or default_color if none was.
static func get_background_color(settings : Dictionary, default_color : Color) -> Color:
	return Color.from_string(str(settings.get(KEY, "")), default_color)
