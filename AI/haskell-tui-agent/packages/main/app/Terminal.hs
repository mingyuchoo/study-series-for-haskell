module Terminal
  ( Terminal
  , with
  , size
  , draw
  , readEvents
  ) where

import Control.Exception (bracket)
import Control.Monad (forever, when)
import Data.Text.Encoding (decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Graphics.Vty
  ( Button (BLeft, BScrollDown, BScrollUp)
  , Cursor (AbsoluteCursor, NoCursor)
  , Event (EvKey, EvMouseDown, EvPaste, EvResize)
  , Image
  , Mode (BracketedPaste, Mouse)
  , Picture (picCursor)
  , Vty
  , defaultConfig
  , displayBounds
  , nextEvent
  , outputIface
  , picForImage
  , setMode
  , shutdown
  , supportsMode
  , update
  )
import Graphics.Vty.CrossPlatform (mkVty)
import Presentation.App qualified as App

newtype Terminal = Terminal Vty

open :: IO Terminal
open = do
  vty <- mkVty defaultConfig
  let output = outputIface vty
  when (supportsMode output BracketedPaste) (setMode output BracketedPaste True)
  when (supportsMode output Mouse) (setMode output Mouse True)
  pure (Terminal vty)

wheelRows :: Int
wheelRows = 3

close :: Terminal -> IO ()
close (Terminal vty) = shutdown vty

with :: (Terminal -> IO a) -> IO a
with = bracket open close

size :: Terminal -> IO (Int, Int)
size (Terminal vty) = displayBounds (outputIface vty)

draw :: Terminal -> Image -> Maybe (Int, Int) -> IO ()
draw (Terminal vty) image cursor =
  update
    vty
    (picForImage image) {picCursor = maybe NoCursor (uncurry AbsoluteCursor) cursor}

readEvents :: Terminal -> (App.Message -> IO ()) -> IO ()
readEvents (Terminal vty) post = forever $ do
  event <- nextEvent vty
  case event of
    EvKey key modifiers -> post (App.Key key modifiers)
    EvPaste bytes -> post (App.Pasted (decodeUtf8With lenientDecode bytes))
    EvResize columns rows -> post (App.Resized columns rows)
    EvMouseDown column row BLeft _ -> post (App.Clicked column row)
    EvMouseDown _ _ BScrollUp _ -> post (App.Wheel wheelRows)
    EvMouseDown _ _ BScrollDown _ -> post (App.Wheel (negate wheelRows))
    _ -> pure ()
