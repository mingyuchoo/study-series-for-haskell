module AnsiTest (tests) where

import Data.Text (Text)
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Ansi qualified as Ansi
import Presentation.Transcript (Segment (..))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

parsed :: Text -> [(Attr, Text)]
parsed source = [(segment.attr, segment.text) | segment <- snd (Ansi.line Ansi.plain source)]

fore :: Attributes.Color -> Attr
fore = Attributes.withForeColor Attributes.defAttr

tests :: [TestTree]
tests =
  [ testCase "text without sequences is one plain piece" $ do
      assertEqual "plain" [(Attributes.defAttr, "plain text")] (parsed "plain text")
      assertEqual "empty" [] (parsed "")
  , testCase "the basic and bright colours are read" $ do
      assertEqual
        "foreground"
        [ (fore (Attributes.ISOColor 1), "a")
        , (fore (Attributes.ISOColor 12), "b")
        , (Attributes.defAttr, "c")
        ]
        (parsed "\ESC[31ma\ESC[94mb\ESC[39mc")
      assertEqual
        "background"
        [(Attributes.withBackColor Attributes.defAttr (Attributes.ISOColor 4), "a")]
        (parsed "\ESC[44ma\ESC[49m")
  , testCase "styles are switched on and off" $ do
      assertEqual
        "bold then off"
        [ (Attributes.defAttr `Attributes.withStyle` Attributes.bold, "a")
        , (Attributes.defAttr, "b")
        ]
        (parsed "\ESC[1ma\ESC[22mb")
      assertEqual
        "several at once"
        [
          ( fore (Attributes.ISOColor 2)
              `Attributes.withStyle` Attributes.bold
              `Attributes.withStyle` Attributes.underline
          , "a"
          )
        ]
        (parsed "\ESC[1;4;32ma\ESC[m")
  , testCase "the 256-colour and direct forms are read" $ do
      assertEqual
        "indexed"
        [(fore (Attributes.ISOColor 9), "a"), (fore (Attributes.Color240 180), "b")]
        (parsed "\ESC[38;5;9ma\ESC[38;5;196mb")
      assertEqual
        "direct"
        [(fore (Attributes.rgbColor (255 :: Int) 0 0), "a")]
        (parsed "\ESC[38;2;255;0;0ma")
      assertEqual "out of range" [(Attributes.defAttr, "a")] (parsed "\ESC[38;5;999ma")
  , testCase "other sequences, carriage returns and control characters are dropped" $ do
      assertEqual "cursor" [(Attributes.defAttr, "ab")] (parsed "a\ESC[2K\ESC[1Gb")
      assertEqual "title" [(Attributes.defAttr, "ready")] (parsed "\ESC]0;window\BELready")
      assertEqual "overwritten" [(Attributes.defAttr, "done")] (parsed "10%\r50%\rdone\r")
      assertEqual "tab and bell" [(Attributes.defAttr, "a    b")] (parsed "a\tb\BEL")
      assertEqual "cut off" [(Attributes.defAttr, "half")] (parsed "half\ESC[3")
  , testCase "colour set before a carriage return still applies after it" $
      assertEqual
        "carried"
        [(fore (Attributes.ISOColor 3), "done")]
        (parsed "\ESC[33m10%\rdone")
  , testCase "the paint in force is handed on to the next line" $ do
      let (paint, _) = Ansi.line Ansi.plain "\ESC[1;35mopen"
          (closed, segments) = Ansi.line paint "more\ESC[0m"
      assertEqual "open" True paint.bold
      assertEqual
        "continued"
        [fore (Attributes.ISOColor 5) `Attributes.withStyle` Attributes.bold]
        (map (.attr) segments)
      assertEqual "closed" Ansi.plain closed
  , testCase "neighbouring pieces in the same paint are joined" $
      assertEqual "joined" [(Attributes.defAttr, "abc")] (parsed "a\ESC[0mb\ESC[2Kc")
  ]
