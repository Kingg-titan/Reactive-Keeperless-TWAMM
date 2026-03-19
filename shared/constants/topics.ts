export const TOPICS = {
  orderCreated: 'OrderCreated(bytes32,address,bytes32,address,address,uint256,uint256,uint256,uint256)',
  orderCancelled: 'OrderCancelled(bytes32,address,uint64,uint256)',
  sliceExecuted: 'SliceExecuted(bytes32,uint64,uint256,uint256,uint256,uint256)',
  orderCompleted: 'OrderCompleted(bytes32,address,uint64,uint256)',
  heartbeat: 'TWAMMHeartbeat(bytes32,address,uint256,uint256)',
  ping: 'Ping(bytes32,address,uint256,uint256)',
} as const
