module Hfm.Domain.Theme
  ( Theme (..)
  , themeName
  , themes
  ) where

import Data.Text (Text)

data Theme
  = Light
  | Dark
  | Monokai
  | SolarizedLight
  | SolarizedDark
  | TomorrowNightBlue
  | GruvboxDark
  | GruvboxLight
  | Campbell
  | Dracula
  | Gnome
  | HighContrast
  | Horizon
  | Nord
  | Tango
  | VSCode
  | Xterm
  deriving (Bounded, Enum, Eq, Show)

themes :: [Theme]
themes = [minBound .. maxBound]

themeName :: Theme -> Text
themeName Light             = "Light"
themeName Dark              = "Dark"
themeName Monokai           = "Monokai"
themeName SolarizedLight    = "Solarized Light"
themeName SolarizedDark     = "Solarized Dark"
themeName TomorrowNightBlue = "Tomorrow Night Blue"
themeName GruvboxDark       = "Gruvbox Dark"
themeName GruvboxLight      = "Gruvbox Light"
themeName Campbell          = "Campbell"
themeName Dracula           = "Dracula"
themeName Gnome             = "GNOME"
themeName HighContrast      = "High Contrast"
themeName Horizon           = "Horizon"
themeName Nord              = "Nord"
themeName Tango             = "Tango"
themeName VSCode            = "VS Code"
themeName Xterm             = "Xterm"
