class_name PartData extends Resource
## One rocket part. Create one .tres per part in res://Data/Parts/

enum Category { NOSE, BODY, FINS, ENGINE, STICKER, SEPARATOR }
enum State { OWNED, BUYABLE, LEVEL_LOCKED }

@export var id: StringName
@export var display_name := ""
@export var category: Category = Category.NOSE
@export var icon: Texture2D      # tray thumbnail
@export var sprite: Texture2D    # texture used on the assembled rocket
@export var star_cost := 0       # 0 = free
@export var unlock_level := 1
@export var stats := {"weight": 1.0, "thrust": 1.0, "fuel": 1.0}  # used later by the flight scene
