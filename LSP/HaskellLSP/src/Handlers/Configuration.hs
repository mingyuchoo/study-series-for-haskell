{-# LANGUAGE OverloadedStrings #-}

module Handlers.Configuration
    ( applyConfigurationChanges
    , handleConfigurationChange
    , parseConfigurationSettings
    ) where

import           Control.Monad.IO.Class (MonadIO, liftIO)

import           Data.Aeson             (Result (..), Value, fromJSON)
import qualified Data.Aeson             as Aeson
import qualified Data.Aeson.KeyMap      as KeyMap

import           Flow                   ((<|))

import           LSP.Types              (ServerConfig (..))

handleConfigurationChange :: (MonadIO m) => ServerConfig -> Value -> m ()
handleConfigurationChange currentConfig settings = do
  liftIO <| putStrLn "Configuration change notification received"
  liftIO <| putStrLn <| "Current config: " <> show currentConfig

  case parseConfigurationSettings settings of
    Just newConfig -> do
      let updatedConfig = applyConfigurationChanges currentConfig newConfig
      liftIO <| putStrLn <| "Configuration updated: " <> show updatedConfig
    Nothing ->
      liftIO <| putStrLn "Failed to parse configuration settings, keeping current config"

parseConfigurationSettings :: Value -> Maybe ServerConfig
parseConfigurationSettings settings =
  case fromJSON settings of
    Success config -> Just config
    Aeson.Error _err ->
      extractNestedConfig settings
  where
    extractNestedConfig :: Value -> Maybe ServerConfig
    extractNestedConfig (Aeson.Object obj) =
      case KeyMap.lookup "haskellLSP" obj of
        Just nested -> case fromJSON nested of
          Success config -> Just config
          Aeson.Error _  -> Nothing
        Nothing -> Nothing
    extractNestedConfig _ = Nothing

applyConfigurationChanges :: ServerConfig -> ServerConfig -> ServerConfig
applyConfigurationChanges _currentConfig newConfig = newConfig
