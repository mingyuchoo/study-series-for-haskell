{-# LANGUAGE OverloadedStrings #-}

module Lib
  ( someFunc
  ) where

import Web.Scotty

someFunc :: IO ()
someFunc =
  scotty 4000 $
    get "/" $
      html "<h1>Hello, World!</h1>"
