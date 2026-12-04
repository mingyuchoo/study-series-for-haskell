module Terminal
  ( Terminal
  , with
  , size
  , draw
  , suspend
  ) where

import Control.Concurrent.Async (Async, async, cancel)
import Control.Exception (bracket, finally)
import Control.Monad (forever, when)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Text.Encoding (decodeUtf8With)
import Data.Text.Encoding.Error (lenientDecode)
import Graphics.Vty
  ( Button (BScrollDown, BScrollUp)
  , Cursor (AbsoluteCursor)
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

data Screen = Screen
  { vty :: Vty
  , reader :: Async ()
  }

data Terminal = Terminal
  { screen :: IORef Screen
  , post :: App.Message -> IO ()
  }

acquire :: (App.Message -> IO ()) -> IO Screen
acquire post = do
  vty <- mkVty defaultConfig
  let output = outputIface vty
  when (supportsMode output BracketedPaste) (setMode output BracketedPaste True)
  when (supportsMode output Mouse) (setMode output Mouse True)
  reader <- async (readEvents vty post)
  pure Screen {vty, reader}

release :: Terminal -> IO ()
release terminal = do
  current <- readIORef terminal.screen
  cancel current.reader
  shutdown current.vty

open :: (App.Message -> IO ()) -> IO Terminal
open post = do
  screen <- acquire post >>= newIORef
  pure Terminal {screen, post}

wheelRows :: Int
wheelRows = 3

with :: (App.Message -> IO ()) -> (Terminal -> IO a) -> IO a
with post = bracket (open post) release

suspend :: Terminal -> IO a -> IO a
suspend terminal action =
  (release terminal >> action)
    `finally` (acquire terminal.post >>= writeIORef terminal.screen)

size :: Terminal -> IO (Int, Int)
size terminal = do
  current <- readIORef terminal.screen
  displayBounds (outputIface current.vty)

draw :: Terminal -> Image -> (Int, Int) -> IO ()
draw terminal image (column, row) = do
  current <- readIORef terminal.screen
  update current.vty (picForImage image) {picCursor = AbsoluteCursor column row}

readEvents :: Vty -> (App.Message -> IO ()) -> IO ()
readEvents vty post = forever $ do
  event <- nextEvent vty
  case event of
    EvKey key modifiers -> post (App.Key key modifiers)
    EvPaste bytes -> post (App.Pasted (decodeUtf8With lenientDecode bytes))
    EvResize columns rows -> post (App.Resized columns rows)
    EvMouseDown _ _ BScrollUp _ -> post (App.Wheel wheelRows)
    EvMouseDown _ _ BScrollDown _ -> post (App.Wheel (negate wheelRows))
    _ -> pure ()
