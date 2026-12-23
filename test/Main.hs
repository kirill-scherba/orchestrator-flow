{-# LANGUAGE OverloadedStrings #-}
module Main where

import Control.Monad (unless)
import qualified Flow.AST as F
import Outline (outline)
import System.Exit (die)
import Test.QuickCheck

assertEqual :: String -> String -> String -> IO ()
assertEqual name expected actual =
    unless (actual == expected) (die (name ++ ": got " ++ show actual))

main :: IO ()
main = do
    testAST
    assertEqual "empty" "" (outline "# Notes\n\n")
    assertEqual "metadata" "" (outline "defaults:\n    retry 0\nconst A = \"x:\"\n")
    assertEqual "CRLF" "Ready:\n    a: x -> Done\n"
        (outline "Ready:\r\n    # Hidden:\r\n    a: x -> Done\r\n        prompt $A\r\n")
    let documented = "Ready:\n    ## Plan: first step\n    ##\n    ## Save it\n    disabled a: x -> Done\n"
    assertEqual "multiline description" documented (outline documented)
    assertEqual "detached descriptions" "Ready:\n    a: x -> Done\n"
        (outline "Ready:\n    ## Detached\n\n    ## Hidden\n    # Break\n    a: x -> Done\n    ## Orphan\n")
    let rule = "Ready:\n    developer: plan/approved -> InProgress\n"
    result <- quickCheckResult $ \(PrintableString value) ->
        outline (rule ++ "        prompt " ++ show value ++ "\n") == rule
    unless (isSuccess result) (die "A field changed the outline")

testAST :: IO ()
testAST = do
    let at = F.At (F.Span 0 1)
        agent = at (F.Agent (F.Literal "architect"))
        merge = at (F.Type (F.Literal "merge"))
        bridge = Just (F.Literal "bridge")
        progress = at (F.Alias "InProgress")
        review = at (F.Alias "InReview")
        start = at (F.OnStart (F.SetStatus progress))
        task = F.Scenario "task_maker" False Nothing
            (F.Transition [at (F.Required "plan/improve"), at (F.Forbidden "plan/approved")] review)
            [agent, start]
    unless (F.effectiveType [] == bridge) (die "Missing implicit bridge")
    unless (F.effectiveType [at (F.OnComplete (F.AddLabels [F.Literal "assigned"]))] == bridge)
        (die "A completion hook suppressed the implicit bridge")
    unless (F.effectiveType (F.fields task) == Nothing) (die "Agent became a bridge")
    unless (all ((== Just (F.Literal "merge")) . F.effectiveType)
        [[merge], [agent, merge], [merge, agent]]) (die "Explicit type lost precedence")
    unless (F.target (F.trigger task) == review && start `elem` F.fields task)
        (die "Start hook and board target must remain independent")
