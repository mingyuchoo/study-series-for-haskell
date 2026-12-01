module Main (main) where

import AppTest qualified
import ApprovalTest qualified
import CommandTest qualified
import EditorTest qualified
import LayoutTest qualified
import MarkdownTest qualified
import RenderTest qualified
import Test.Tasty (defaultMain, testGroup)
import TranscriptTest qualified
import ViewTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "presentation"
      [ testGroup "layout" LayoutTest.tests
      , testGroup "markdown" MarkdownTest.tests
      , testGroup "render" RenderTest.tests
      , testGroup "approval" ApprovalTest.tests
      , testGroup "command" CommandTest.tests
      , testGroup "editor" EditorTest.tests
      , testGroup "transcript" TranscriptTest.tests
      , testGroup "app" AppTest.tests
      , testGroup "view" ViewTest.tests
      ]
