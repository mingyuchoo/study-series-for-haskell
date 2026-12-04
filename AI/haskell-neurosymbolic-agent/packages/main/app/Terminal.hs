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
  , Key (KPageDown, KPageUp)
  , Mode (BracketedPaste, Mouse)
  , Modifier (MCtrl, MMeta, MShift)
  , Picture (picCursor)
  , Vty
  , configInputMap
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
  vty <- mkVty defaultConfig {configInputMap = pagingKeys}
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

pagingKeys :: [(Maybe String, String, Event)]
pagingKeys =
  [ (Nothing, "\ESC[" <> page <> ";" <> code <> "~", EvKey key [modifier])
  | (page, key) <- [("5", KPageUp), ("6", KPageDown)]
  , (code, modifier) <- [("2", MShift), ("3", MMeta), ("5", MCtrl)]
  ]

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
    EvMouseDown column row BScrollUp _ -> post (App.Wheel wheelRows (column, row))
    EvMouseDown column row BScrollDown _ -> post (App.Wheel (negate wheelRows) (column, row))
    _ -> pure ()
