module Main
  ( main
  ) where

import System.IO (hSetEncoding, stderr, stdout, utf8)
import Test.HUnit (Test (..), runTestTTAndExit)

import DerivingSpec (derivingTests)
import DomainSpec (domainTests)
import OrgSpec (orgTests)
import RouteSpec (routeTests)
import SecuritySpec (securityTests)

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  runTestTTAndExit $
    TestList [routeTests, orgTests, securityTests, domainTests, derivingTests]
