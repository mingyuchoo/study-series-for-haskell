module Main (main) where

import AnsiTest qualified
import AppTest qualified
import ApprovalTest qualified
import CommandTest qualified
import ComposerTest qualified
import EditorTest qualified
import InspectionTest qualified
import LayoutTest qualified
import MarkdownTest qualified
import OrgTest qualified
import PaneTest qualified
import PathCompletionTest qualified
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
      , testGroup "org" OrgTest.tests
      , testGroup "render" RenderTest.tests
      , testGroup "approval" ApprovalTest.tests
      , testGroup "command" CommandTest.tests
      , testGroup "editor" EditorTest.tests
      , testGroup "composer" ComposerTest.tests
      , testGroup "inspection" InspectionTest.tests
      , testGroup "path completion" PathCompletionTest.tests
      , testGroup "pane" PaneTest.tests
      , testGroup "ansi" AnsiTest.tests
      , testGroup "transcript" TranscriptTest.tests
      , testGroup "app" AppTest.tests
      , testGroup "view" ViewTest.tests
      ]
