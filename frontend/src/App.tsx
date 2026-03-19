import { useMemo, useState } from 'react'

import engineAbi from '../../shared/abis/TWAMMEngine.json'
import reactiveAbi from '../../shared/abis/TWAMMReactive.json'
import uniswapMark from '../../assets/uniswap-v4-mark.svg'
import reactiveMark from '../../assets/reactive-mark.svg'

const now = Math.floor(Date.now() / 1000)

type UiOrder = {
  orderId: string
  poolId: string
  tokenIn: string
  tokenOut: string
  totalAmount: number
  executedAmount: number
  startTime: number
  endTime: number
  sliceInterval: number
  slicesExecuted: number
  expectedImpactBps: number
}

const seedOrders: UiOrder[] = [
  {
    orderId: '0x9f..a1',
    poolId: 'ETH/USDC-30bp',
    tokenIn: 'ETH',
    tokenOut: 'USDC',
    totalAmount: 100,
    executedAmount: 42,
    startTime: now - 3600,
    endTime: now + 3 * 3600,
    sliceInterval: 300,
    slicesExecuted: 12,
    expectedImpactBps: 18,
  },
  {
    orderId: '0xa3..77',
    poolId: 'WBTC/USDC-5bp',
    tokenIn: 'WBTC',
    tokenOut: 'USDC',
    totalAmount: 15,
    executedAmount: 5,
    startTime: now - 1800,
    endTime: now + 5 * 3600,
    sliceInterval: 600,
    slicesExecuted: 5,
    expectedImpactBps: 11,
  },
]

function pct(order: UiOrder) {
  return Math.min(100, Math.max(0, (order.executedAmount / order.totalAmount) * 100))
}

function remainingSeconds(order: UiOrder) {
  return Math.max(0, order.endTime - Math.floor(Date.now() / 1000))
}

function formatDuration(seconds: number) {
  const h = Math.floor(seconds / 3600)
  const m = Math.floor((seconds % 3600) / 60)
  return `${h}h ${m}m`
}

export default function App() {
  const [orders, setOrders] = useState<UiOrder[]>(seedOrders)

  const [form, setForm] = useState({
    pair: 'ETH/USDC-30bp',
    tokenIn: 'ETH',
    tokenOut: 'USDC',
    totalAmount: '50',
    durationHours: '6',
    sliceInterval: '300',
  })

  const totals = useMemo(() => {
    const totalNotional = orders.reduce((acc, o) => acc + o.totalAmount, 0)
    const totalExecuted = orders.reduce((acc, o) => acc + o.executedAmount, 0)
    const avgImpact = orders.length
      ? orders.reduce((acc, o) => acc + o.expectedImpactBps, 0) / orders.length
      : 0
    return { totalNotional, totalExecuted, avgImpact }
  }, [orders])

  const createOrder = () => {
    const duration = Number(form.durationHours) * 3600
    const amount = Number(form.totalAmount)
    const interval = Number(form.sliceInterval)

    if (!duration || !amount || !interval) return

    const item: UiOrder = {
      orderId: `0x${Math.random().toString(16).slice(2, 8)}..${Math.random().toString(16).slice(2, 4)}`,
      poolId: form.pair,
      tokenIn: form.tokenIn,
      tokenOut: form.tokenOut,
      totalAmount: amount,
      executedAmount: 0,
      startTime: Math.floor(Date.now() / 1000),
      endTime: Math.floor(Date.now() / 1000) + duration,
      sliceInterval: interval,
      slicesExecuted: 0,
      expectedImpactBps: Math.max(5, Math.min(40, Math.round(60 / Math.sqrt(amount + 1)))),
    }

    setOrders((prev) => [item, ...prev])
  }

  return (
    <main className="shell">
      <section className="hero">
        <div className="marks">
          <img src={uniswapMark} alt="Uniswap v4" />
          <img src={reactiveMark} alt="Reactive" />
        </div>
        <h1>Reactive Keeperless TWAMM</h1>
        <p>
          Event-driven slice execution for large swaps. Primary heartbeat: Uniswap v4 hook telemetry. Backup heartbeat:
          permissionless ping logs.
        </p>
        <div className="heroStats">
          <article>
            <span>Total Notional</span>
            <strong>{totals.totalNotional.toFixed(2)}</strong>
          </article>
          <article>
            <span>Total Executed</span>
            <strong>{totals.totalExecuted.toFixed(2)}</strong>
          </article>
          <article>
            <span>Avg Impact</span>
            <strong>{totals.avgImpact.toFixed(1)} bps</strong>
          </article>
          <article>
            <span>ABI Sources</span>
            <strong>{engineAbi.length + reactiveAbi.length} entries</strong>
          </article>
        </div>
      </section>

      <section className="grid">
        <div className="panel">
          <h2>Create TWAMM Order</h2>
          <div className="formRow">
            <label>Pool</label>
            <input value={form.pair} onChange={(e) => setForm((p) => ({ ...p, pair: e.target.value }))} />
          </div>
          <div className="inlineRow">
            <div className="formRow">
              <label>Token In</label>
              <input value={form.tokenIn} onChange={(e) => setForm((p) => ({ ...p, tokenIn: e.target.value }))} />
            </div>
            <div className="formRow">
              <label>Token Out</label>
              <input value={form.tokenOut} onChange={(e) => setForm((p) => ({ ...p, tokenOut: e.target.value }))} />
            </div>
          </div>
          <div className="inlineRow">
            <div className="formRow">
              <label>Total Amount</label>
              <input value={form.totalAmount} onChange={(e) => setForm((p) => ({ ...p, totalAmount: e.target.value }))} />
            </div>
            <div className="formRow">
              <label>Duration (h)</label>
              <input
                value={form.durationHours}
                onChange={(e) => setForm((p) => ({ ...p, durationHours: e.target.value }))}
              />
            </div>
          </div>
          <div className="formRow">
            <label>Slice Interval (s)</label>
            <input
              value={form.sliceInterval}
              onChange={(e) => setForm((p) => ({ ...p, sliceInterval: e.target.value }))}
            />
          </div>
          <button onClick={createOrder}>Queue Order</button>
        </div>

        <div className="panel">
          <h2>Execution Timeline</h2>
          <div className="timeline">
            {orders.slice(0, 5).map((o) => (
              <div className="timelineRow" key={o.orderId}>
                <header>
                  <strong>{o.orderId}</strong>
                  <span>{o.poolId}</span>
                </header>
                <div className="track">
                  <div style={{ width: `${pct(o)}%` }} />
                </div>
                <footer>
                  <span>{pct(o).toFixed(1)}%</span>
                  <span>{formatDuration(remainingSeconds(o))} left</span>
                  <span>{o.slicesExecuted} slices</span>
                </footer>
              </div>
            ))}
          </div>
        </div>
      </section>

      <section className="orders">
        <h2>TWAMM Orders</h2>
        <div className="table">
          <div className="thead">
            <span>Order</span>
            <span>Pair</span>
            <span>Progress</span>
            <span>Remaining</span>
            <span>Slices</span>
            <span>Impact</span>
          </div>
          {orders.map((o) => (
            <div className="trow" key={`${o.orderId}-${o.startTime}`}>
              <span>{o.orderId}</span>
              <span>{o.tokenIn}/{o.tokenOut}</span>
              <span>{pct(o).toFixed(1)}%</span>
              <span>{formatDuration(remainingSeconds(o))}</span>
              <span>{o.slicesExecuted}</span>
              <span>{o.expectedImpactBps} bps</span>
            </div>
          ))}
        </div>
      </section>
    </main>
  )
}
