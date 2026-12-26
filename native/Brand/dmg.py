"""How the disk image looks in Finder, for dmgbuild. The places match Brand/dmg.swift. No hide_extensions: it marks the app, and that breaks its signature."""
app = defines['app']; files = [app]; symlinks = {'Applications': '/Applications'}; format = 'ULFO'; filesystem = 'HFS+'
background = defines['background']; icon = 'Resources/AppIcon.icns'; default_view = 'icon-view'; window_rect = ((240, 200), (660, 476)); icon_size = 112; text_size = 13
icon_locations = {'Nokto.app': (190, 228), 'Applications': (470, 228)}; show_toolbar = False; show_status_bar = False; show_tab_view = False; show_pathbar = False; show_sidebar = False; include_icon_view_settings = True
