module Hfm.Tui.Theme
  ( effectiveTheme
  , themeAttributes
  ) where

import Brick (AttrMap, attrMap, attrName, on)
import Brick.Widgets.List (listSelectedAttr, listSelectedFocusedAttr)

import Graphics.Vty qualified as V

import Hfm.Application.State (AppState (..))
import Hfm.Domain.Selection (selectedElement)
import Hfm.Domain.Theme

data Palette = Palette
  { foreground          :: Int
  , background          :: Int
  , surface             :: Int
  , barForeground       :: Int
  , barBackground       :: Int
  , accent              :: Int
  , selectionForeground :: Int
  , selectionBackground :: Int
  , inactiveSelection   :: Int
  , keyword             :: Int
  , stringColor         :: Int
  , number              :: Int
  , comment             :: Int
  }

palette :: Theme -> Palette
palette Light = Palette
  0x000000 0xFFFFFF 0xF3F3F3 0xFFFFFF 0x007ACC 0x0451A5
  0xFFFFFF 0x007ACC 0xE5EBF1 0x0000FF 0xA31515 0x098658 0x008000
palette Dark = Palette
  0xD4D4D4 0x1E1E1E 0x252526 0xFFFFFF 0x007ACC 0x569CD6
  0xFFFFFF 0x094771 0x3A3D41 0x569CD6 0xCE9178 0xB5CEA8 0x6A9955
palette Monokai = Palette
  0xF8F8F2 0x272822 0x1E1F1C 0xF8F8F2 0x414339 0xA6E22E
  0xF8F8F2 0x75715E 0x414339 0xF92672 0xE6DB74 0xAE81FF 0x88846F
palette SolarizedLight = Palette
  0x657B83 0xFDF6E3 0xEEE8D5 0x586E75 0xEEE8D5 0x268BD2
  0x073642 0xDFCA88 0xD1CBB8 0x859900 0x2AA198 0xD33682 0x93A1A1
palette SolarizedDark = Palette
  0x839496 0x002B36 0x073642 0x93A1A1 0x00212B 0x2AA198
  0xEEE8D5 0x005A6F 0x004454 0x859900 0x2AA198 0xD33682 0x586E75
palette TomorrowNightBlue = Palette
  0xFFFFFF 0x002451 0x001C40 0xFFFFFF 0x001126 0xBBDAFF
  0xFFFFFF 0x003F8E 0x00346E 0xFF9DA4 0xD1F1A9 0xFFC58F 0x7285B7
palette GruvboxDark = Palette
  0xEBDBB2 0x282828 0x3C3836 0xEBDBB2 0x504945 0x83A598
  0xFBF1C7 0x665C54 0x504945 0xFB4934 0xB8BB26 0xD3869B 0x928374
palette GruvboxLight = Palette
  0x3C3836 0xFBF1C7 0xEBDBB2 0x3C3836 0xD5C4A1 0x076678
  0x282828 0xBDAE93 0xD5C4A1 0x9D0006 0x79740E 0x8F3F71 0x928374
-- The themes below use the dark variants of Ubuntu's terminal (Ptyxis) palettes.
palette Campbell = Palette
  0x777777 0x0C0C0C 0x202020 0xCCCCCC 0x202020 0x3A96DD
  0xF2F2F2 0x0037DA 0x202020 0xE74856 0xC19C00 0x61D6D6 0x13A10E
palette Dracula = Palette
  0xF8F8F2 0x282A36 0x21222C 0xF8F8F2 0x44475A 0x8BE9FD
  0xFFFFFF 0x6272A4 0x44475A 0xFF79C6 0xF1FA8C 0xBD93F9 0x6272A4
palette Gnome = Palette
  0xFFFFFF 0x1C1C1F 0x2E2E32 0xFFFFFF 0x2E2E32 0x51A1FF
  0xFFFFFF 0x1E78E4 0x5E5C64 0xC061CB 0x57E389 0xF8E45C 0xC0BFBC
palette HighContrast = Palette
  0xCFCFCF 0x000000 0x1E1E1E 0xF2F2F2 0x303030 0x33C7DE
  0x000000 0xFFFFFF 0x303030 0xC061CB 0xF66151 0xE9AD0C 0x33D17A
palette Horizon = Palette
  0xFDF0ED 0x1C1E26 0x232530 0xFADAD1 0x232530 0x26BBD9
  0xFDF0ED 0x4B4E66 0x2E303E 0xEE64AE 0xFAB795 0x59E3E3 0x6C6F93
palette Nord = Palette
  0xD8DEE9 0x2E3440 0x3B4252 0xECEFF4 0x3B4252 0x88C0D0
  0x2E3440 0x88C0D0 0x4C566A 0x81A1C1 0xA3BE8C 0xB48EAD 0x7B88A1
palette Tango = Palette
  0xD3D7CF 0x2E3436 0x555753 0xEEEEEC 0x555753 0x729FCF
  0xEEEEEC 0x3465A4 0x555753 0xAD7FA8 0x8AE234 0xFCE94F 0x888A85
palette VSCode = Palette
  0xCCCCCC 0x1E1E1E 0x252526 0xFFFFFF 0x007ACC 0x3DD5E7
  0xFFFFFF 0x094771 0x3A3D41 0x44AAE6 0xE5B684 0x39E9A8 0x598489
palette Xterm = Palette
  0xFFFFFF 0x000000 0x333333 0x000000 0xE5E5E5 0x00CDCD
  0xFFFFFF 0x0000EE 0x4D4D4D 0xFF00FF 0x00CD00 0xCDCD00 0x7F7F7F

rgb :: Int -> V.Color
rgb value = V.rgbColor (value `div` 65536) ((value `div` 256) `mod` 256) (value `mod` 256)

effectiveTheme :: AppState -> Theme
effectiveTheme st = maybe (stTheme st) snd (stThemePicker st >>= selectedElement)

themeAttributes :: Theme -> AttrMap
themeAttributes theme =
  let p = palette theme
      base = rgb (foreground p) `on` rgb (background p)
      bars = rgb (barForeground p) `on` rgb (barBackground p)
      selected = rgb (selectionForeground p) `on` rgb (selectionBackground p)
      inactive = rgb (foreground p) `on` rgb (inactiveSelection p)
      syntax color = rgb color `on` rgb (background p)
  in attrMap base
    [ (listSelectedAttr, inactive)
    , (listSelectedFocusedAttr, selected)
    , (attrName "default", base)
    , (attrName "header", bars)
    , (attrName "keys", bars)
    , (attrName "status", bars)
    , (attrName "input", rgb (foreground p) `on` rgb (surface p))
    , (attrName "active", rgb (accent p) `on` rgb (background p))
    , (attrName "inactive", base)
    , (attrName "selected", selected)
    , (attrName "selectedInactive", inactive)
    , (attrName "syntax.keyword", syntax (keyword p))
    , (attrName "syntax.type", syntax (accent p))
    , (attrName "syntax.number", syntax (number p))
    , (attrName "syntax.string", syntax (stringColor p))
    , (attrName "syntax.comment", syntax (comment p))
    , (attrName "syntax.function", syntax (accent p))
    , (attrName "syntax.lineNumber", syntax (comment p))
    ]
