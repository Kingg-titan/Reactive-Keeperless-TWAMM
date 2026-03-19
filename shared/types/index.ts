export type Address = `0x${string}`

export type OrderStatus = 'None' | 'Active' | 'Cancelled' | 'Completed'

export interface TwammOrder {
  orderId: string
  user: Address
  poolId: string
  tokenIn: Address
  tokenOut: Address
  totalAmount: bigint
  executedAmount: bigint
  startTime: bigint
  endTime: bigint
  sliceInterval: bigint
  lastExecutionTime: bigint
  status: OrderStatus
}

export interface ExecutionState {
  sliceNonce: number
  lastCallbackHash: string
  lastCallbackTime: bigint
  totalSlicesExecuted: number
}

export interface UiOrderMetrics {
  progressBps: number
  remainingAmount: bigint
  remainingSeconds: number
}
