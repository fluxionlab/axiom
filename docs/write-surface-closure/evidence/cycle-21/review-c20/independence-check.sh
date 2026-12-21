#!/usr/bin/env bash
# One-off check (design contract 1 C class, "独立性的可核对条件", run-time review c20). Not a gate.
# usage: bash independence-check.sh <cycle> <step-commit>
# Prints lines of the worker's own retro entry and of the proposal section that carry a population row id
# together with a classification / disposition / write-set word. Empty output = the condition holds.
# The worker's question-and-answer item ("向主 agent 的提问") is skipped: its answers are registered decisions.
c=$1; s=$2
{ git show "$s":docs/write-surface-closure/retro.md \
    | awk -v h="## 第 $c 圈 · 工作者" 'index($0,h)==1{f=1;next} /^## /{f=0} f'
  git show "$s":docs/write-surface-closure/write-surface-closure-acceptance.md \
    | awk '/^## 工作者提案$/{f=1} f'
} | awk '/向主 agent (的提问|提过的问题)/{q=1;next} /^(- |[0-9]+\. )\*\*/{q=0} !q' \
  | grep -E '(TR|HX|SC|OV|AD|SW|SN)-[0-9]{3}' \
  | grep -E '本项关闭|交互之内|由声明驱动|内核跨包管道|范围外|处置|加闸|改为私有|保留|暂定|K[0-9]+|写集|对象|分支'
