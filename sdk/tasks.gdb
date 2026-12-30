define mc-tasks
  set $i = 0
  printf "tick=%u tasks=%u\n", mc_snapshot_tick, mc_task_count
  while $i < mc_task_count && $i < sizeof(mc_tasks)/sizeof(mc_tasks[0])
    set $t = &mc_tasks[$i]
    printf "%u %-12s state=%u prio=%u mask=0x%x minFree=%uB\n", $t->xTaskNumber, $t->pcTaskName, $t->eCurrentState, $t->uxCurrentPriority, $t->uxCoreAffinityMask, $t->usStackHighWaterMark * 4
    set $i = $i + 1
  end
end
document mc-tasks
Show the last completed mc_snapshot() or UART t sample. Affinity is not current hart.
end
