{-# LANGUAGE RecordWildCards #-}

module Saju.Domain.Core
  ( Element (..)
  , FunctionRole (..)
  , Person (..)
  , TenGod (..)
  , averageStrength
  , functionRoleToTenGod
  , mingyu
  , strengthForRole
  , tenGodToFunctionRole
  ) where

data Element = Wood | Fire | Earth | Metal | Water
  deriving (Show, Eq, Ord, Enum, Bounded)

data FunctionRole = Input | Self | Output | Value | Control
  deriving (Show, Eq, Ord, Enum, Bounded)

data TenGod = Resource | Peer | Expression | Wealth | Authority
  deriving (Show, Eq, Ord, Enum, Bounded)

data Person = Person
  { dayMaster       :: Element
  , inputStrength   :: Double
  , selfStrength    :: Double
  , outputStrength  :: Double
  , valueStrength   :: Double
  , controlStrength :: Double
  }
  deriving (Show, Eq)

tenGodToFunctionRole :: TenGod -> FunctionRole
tenGodToFunctionRole Resource   = Input
tenGodToFunctionRole Peer       = Self
tenGodToFunctionRole Expression = Output
tenGodToFunctionRole Wealth     = Value
tenGodToFunctionRole Authority  = Control

functionRoleToTenGod :: FunctionRole -> TenGod
functionRoleToTenGod Input   = Resource
functionRoleToTenGod Self    = Peer
functionRoleToTenGod Output  = Expression
functionRoleToTenGod Value   = Wealth
functionRoleToTenGod Control = Authority

strengthForRole :: FunctionRole -> Person -> Double
strengthForRole Input   = inputStrength
strengthForRole Self    = selfStrength
strengthForRole Output  = outputStrength
strengthForRole Value   = valueStrength
strengthForRole Control = controlStrength

averageStrength :: Person -> Double
averageStrength Person {..} =
  ( inputStrength
      + selfStrength
      + outputStrength
      + valueStrength
      + controlStrength
  )
    / 5

mingyu :: Person
mingyu =
  Person
    { dayMaster = Fire
    , inputStrength = 0.70
    , selfStrength = 0.55
    , outputStrength = 0.75
    , valueStrength = 0.85
    , controlStrength = 0.75
    }
