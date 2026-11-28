module Main (main) where

import Test.Hspec (hspec)
import qualified Todo.Cli.OptionsSpec
import qualified Todo.Cli.RenderSpec

main :: IO ()
main = hspec $ do
  Todo.Cli.OptionsSpec.spec
  Todo.Cli.RenderSpec.spec
