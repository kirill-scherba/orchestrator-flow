{-# LANGUAGE OverloadedStrings #-}
module Flow.AST where

import Data.Text (Text)
import Numeric.Natural (Natural)

-- Half-open character offsets into the source. Keep duplicates until validation.
data Span = Span { startOffset :: Int, endOffset :: Int }
    deriving (Eq, Show)

data Located a = At Span a deriving (Eq, Show)

newtype Workflow = Workflow [Located Declaration] deriving (Eq, Show)

data Declaration
    = Settings Text [Entry]
    | Statuses [Located (Text, Text)]
    | Terminal [Located Status]
    | Defaults [Located Field]
    | Constant Text Text
    | Board (Located Status) [Located (Scenario Transition)]
    | Schedule [Located (Scenario Hours)]
    | AfterMerge [Located (Scenario ())]
    deriving (Eq, Show)

-- Infrastructure values are syntax only. Never read the environment here.
type Entry = Located (Text, Value)
data Value
    = Object [Entry]
    | Array [Located Value]
    | StringValue Text
    | IntegerValue Integer
    | BooleanValue Bool
    | Environment Text
    deriving (Eq, Show)

-- A quoted board name bypasses alias lookup.
data Status = Alias Text | Exact Text deriving (Eq, Show)
data Label = Required Text | Forbidden Text deriving (Eq, Show)
data Transition = Transition
    { conditions :: [Located Label]
    , target :: Located Status
    } deriving (Eq, Show)

-- The checker must reject zero.
newtype Hours = Hours Natural deriving (Eq, Show)

-- Only board scenarios carry a target. Schedules carry an interval instead.
data Scenario header = Scenario
    { name :: Text
    , disabled :: Bool
    , description :: Maybe (Located Text)
    , trigger :: header
    , fields :: [Located Field]
    } deriving (Eq, Show)

data Expr = Literal Text | Reference Text deriving (Eq, Show)
data Hook = SetStatus (Located Status) | Action Expr | AddLabels [Expr]
    deriving (Eq, Show)

data Field
    = Type Expr | Agent Expr | Model Expr | Prompt Expr
    | Projects [Expr] | Retry Natural | OnFailure Expr
    | OnStart Hook | OnComplete Hook
    | MergeMethod Expr | DeleteBranch Bool | PullMain Bool | RemoveWorktree Bool
    deriving (Eq, Show)

-- Call after resolving defaults. Preserve explicit types and references.
effectiveType :: [Located Field] -> Maybe Expr
effectiveType fs = case [t | At _ (Type t) <- fs] of
    t:_ -> Just t
    [] | any isAgent fs -> Nothing
       | otherwise -> Just (Literal "bridge")
  where
    isAgent (At _ (Agent _)) = True
    isAgent _ = False
