{-# LANGUAGE LambdaCase      #-}
{-# LANGUAGE RecordWildCards #-}

module Saju.Context.WealthPipeline
  ( AssetStage (..)
  , DecisionStage (..)
  , GovernanceStage (..)
  , MindStage (..)
  , PipelineCommand (..)
  , PipelineError (..)
  , PipelineEvent (..)
  , PipelineStage (..)
  , PipelineState (..)
  , ProductStage (..)
  , WealthPipelineContext (..)
  , mkWealthPipelineContext
  , pipelineStageOf
  , runWealthPipeline
  , standardPipelineCommands
  , transitionPipeline
  , wealthPipelineMachine
  ) where

import Saju.DCI.Roles
  ( AssetMonetizer (..)
  , ControlActor (..)
  , DecisionMaker (..)
  , InformationInterpreter (..)
  , InputActor (..)
  , OutputActor (..)
  , SelfActor (..)
  , SystemGovernor (..)
  , ValueActor (..)
  , ValueProducer (..)
  )
import Saju.Domain.Core (Person)
import Saju.Domain.ValueFlow (Asset, Decision, Governance, Information, Mind, Product)
import Saju.StateMachine.Core
  ( ExecutionFailure
  , ExecutionTrace
  , StateMachine (..)
  , TransitionResult (..)
  , runCommands
  )

data WealthPipelineContext = WealthPipelineContext
  { inputRole   :: InputActor
  , selfRole    :: SelfActor
  , outputRole  :: OutputActor
  , valueRole   :: ValueActor
  , controlRole :: ControlActor
  }
  deriving (Show, Eq)

mkWealthPipelineContext :: Person -> WealthPipelineContext
mkWealthPipelineContext person =
  WealthPipelineContext
    { inputRole = InputActor person
    , selfRole = SelfActor person
    , outputRole = OutputActor person
    , valueRole = ValueActor person
    , controlRole = ControlActor person
    }

data MindStage = MindStage
  { msInfo :: Information
  , msMind :: Mind
  }
  deriving (Show, Eq)

data DecisionStage = DecisionStage
  { dsInfo     :: Information
  , dsMind     :: Mind
  , dsDecision :: Decision
  }
  deriving (Show, Eq)

data ProductStage = ProductStage
  { psInfo     :: Information
  , psMind     :: Mind
  , psDecision :: Decision
  , psProduct  :: Product
  }
  deriving (Show, Eq)

data AssetStage = AssetStage
  { asInfo     :: Information
  , asMind     :: Mind
  , asDecision :: Decision
  , asProduct  :: Product
  , asAsset    :: Asset
  }
  deriving (Show, Eq)

data GovernanceStage = GovernanceStage
  { gsInfo       :: Information
  , gsMind       :: Mind
  , gsDecision   :: Decision
  , gsProduct    :: Product
  , gsAsset      :: Asset
  , gsGovernance :: Governance
  }
  deriving (Show, Eq)

data PipelineStage = StageAwaitingInformation | StageMindFormed | StageDecisionMade | StageProductCreated | StageAssetMonetized | StageGovernanceEstablished
  deriving (Show, Eq, Ord, Enum, Bounded)

data PipelineState = AwaitingInformation Information
                   | MindFormed MindStage
                   | DecisionMade DecisionStage
                   | ProductCreated ProductStage
                   | AssetMonetized AssetStage
                   | GovernanceEstablished GovernanceStage
  deriving (Show, Eq)

data PipelineCommand = InterpretInformation | ProcessDecision | ProduceOutput | MonetizeProduct | EstablishGovernance
  deriving (Show, Eq, Ord, Enum, Bounded)

data PipelineEvent = InformationInterpreted Mind
                   | DecisionProcessed Decision
                   | OutputProduced Product
                   | ProductMonetized Asset
                   | GovernanceCompleted Governance
  deriving (Show, Eq)

data PipelineError = InvalidPipelineTransition
  { errCurrentStage     :: PipelineStage
  , errAttemptedCommand :: PipelineCommand
  }
  deriving (Show, Eq)

pipelineStageOf :: PipelineState -> PipelineStage
pipelineStageOf (AwaitingInformation _)   = StageAwaitingInformation
pipelineStageOf (MindFormed _)            = StageMindFormed
pipelineStageOf (DecisionMade _)          = StageDecisionMade
pipelineStageOf (ProductCreated _)        = StageProductCreated
pipelineStageOf (AssetMonetized _)        = StageAssetMonetized
pipelineStageOf (GovernanceEstablished _) = StageGovernanceEstablished

transitionPipeline
  :: WealthPipelineContext
  -> PipelineState
  -> PipelineCommand
  -> TransitionResult PipelineState PipelineEvent PipelineError
transitionPipeline WealthPipelineContext {..} state cmd =
  case (state, cmd) of
    (AwaitingInformation info, InterpretInformation) ->
      let mind = interpretInformation inputRole info
       in Transitioned
            (MindFormed MindStage {msInfo = info, msMind = mind})
            [InformationInterpreted mind]
    (MindFormed MindStage {..}, ProcessDecision) ->
      let decision = makeDecision selfRole msMind
       in Transitioned
            ( DecisionMade
                DecisionStage
                  { dsInfo = msInfo
                  , dsMind = msMind
                  , dsDecision = decision
                  }
            )
            [DecisionProcessed decision]
    (DecisionMade DecisionStage {..}, ProduceOutput) ->
      let prod = produceValue outputRole dsDecision
       in Transitioned
            ( ProductCreated
                ProductStage
                  { psInfo = dsInfo
                  , psMind = dsMind
                  , psDecision = dsDecision
                  , psProduct = prod
                  }
            )
            [OutputProduced prod]
    (ProductCreated ProductStage {..}, MonetizeProduct) ->
      let asset = monetizeProduct valueRole psProduct
       in Transitioned
            ( AssetMonetized
                AssetStage
                  { asInfo = psInfo
                  , asMind = psMind
                  , asDecision = psDecision
                  , asProduct = psProduct
                  , asAsset = asset
                  }
            )
            [ProductMonetized asset]
    (AssetMonetized AssetStage {..}, EstablishGovernance) ->
      let gov = governAsset controlRole asAsset
       in Transitioned
            ( GovernanceEstablished
                GovernanceStage
                  { gsInfo = asInfo
                  , gsMind = asMind
                  , gsDecision = asDecision
                  , gsProduct = asProduct
                  , gsAsset = asAsset
                  , gsGovernance = gov
                  }
            )
            [GovernanceCompleted gov]
    _ ->
      TransitionRejected
        state
        InvalidPipelineTransition
          { errCurrentStage = pipelineStageOf state
          , errAttemptedCommand = cmd
          }

wealthPipelineMachine
  :: StateMachine
       WealthPipelineContext
       PipelineState
       PipelineCommand
       PipelineEvent
       PipelineError
wealthPipelineMachine =
  StateMachine
    { machineStep = transitionPipeline
    , isTerminal = \case
        GovernanceEstablished _ -> True
        _ -> False
    }

standardPipelineCommands :: [PipelineCommand]
standardPipelineCommands =
  [ InterpretInformation
  , ProcessDecision
  , ProduceOutput
  , MonetizeProduct
  , EstablishGovernance
  ]

runWealthPipeline
  :: Person
  -> Information
  -> Either
       (ExecutionFailure PipelineState PipelineCommand PipelineError)
       (ExecutionTrace PipelineState PipelineEvent)
runWealthPipeline person info =
  runCommands
    wealthPipelineMachine
    (mkWealthPipelineContext person)
    (AwaitingInformation info)
    standardPipelineCommands
