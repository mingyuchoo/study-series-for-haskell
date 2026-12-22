module Hfm.Tui.Text
  ( expandTabs
  , safeTxt
  , sanitize
  ) where

import Brick (Widget, textWidth, txt)

import Data.Char (GeneralCategory (..), chr, generalCategory, ord)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T

-- | Render text that may come from file names, file contents or the OS.
-- Vty writes text to the terminal as is, so an unsanitized escape sequence
-- would be executed by the terminal.
safeTxt :: T.Text -> Widget n
safeTxt = txt . sanitize

-- | Replace characters that control the terminal or reorder the text around
-- them with visible symbols.
sanitize :: T.Text -> T.Text
sanitize = T.map visible

visible :: Char -> Char
visible char
  | char < ' ' = chr (0x2400 + ord char)
  | char == '\DEL' = '\x2421'
  | generalCategory char `elem` [Control, LineSeparator, ParagraphSeparator] = replacement
  | isBidiControl char = replacement
  | otherwise = char
  where
    replacement = '\xFFFD'

isBidiControl :: Char -> Bool
isBidiControl char =
  char `elem` ['\x061C', '\x200E', '\x200F']
    || (char >= '\x202A' && char <= '\x202E')
    || (char >= '\x2066' && char <= '\x2069')

-- | Expand tabs in a displayed line and sanitize the rest. The carriage return
-- of a CRLF line ending is dropped.
expandTabs :: T.Text -> T.Text
expandTabs line = T.concat (reverse (snd (T.foldl' expand (0, []) content)))
  where
    content = fromMaybe line (T.stripSuffix "\r" line)
    expand (column, chunks) '\t' =
      let width = 8 - column `mod` 8
      in (column + width, T.replicate width " " : chunks)
    expand (_, chunks) '\n' = (0, "\n" : chunks)
    expand (column, chunks) char =
      let value = T.singleton (visible char)
      in (column + max 0 (textWidth value), value : chunks)
