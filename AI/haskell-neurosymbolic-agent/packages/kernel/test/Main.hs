module Main (main) where

import ProviderTest qualified
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main = defaultMain (testGroup "kernel" [testGroup "provider" ProviderTest.tests])
