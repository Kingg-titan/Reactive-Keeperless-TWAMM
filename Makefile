.PHONY: bootstrap deploy-local deploy-sepolia deploy-reactive demo-local demo-sepolia demo-unichain test coverage frontend-build verify-commits

bootstrap:
	./scripts/bootstrap.sh

deploy-local:
	cd contracts && forge script script/DeployLocal.s.sol:DeployLocalScript \
		--rpc-url $${LOCAL_RPC_URL:-http://127.0.0.1:8545} \
		--broadcast

deploy-sepolia:
	cd contracts && forge script script/DeploySepolia.s.sol:DeploySepoliaScript \
		--rpc-url $${SEPOLIA_RPC_URL} \
		--broadcast

deploy-reactive:
	cd contracts && forge script script/DeployReactive.s.sol:DeployReactiveScript \
		--rpc-url $${REACTIVE_RPC_URL} \
		--broadcast

demo-local:
	cd contracts && forge test --match-test testEndToEndLifecycleProgressesToCompletion -vv

demo-sepolia:
	cd contracts && forge script script/DeploySepolia.s.sol:DeploySepoliaScript \
		--rpc-url $${SEPOLIA_RPC_URL} \
		--broadcast --slow

demo-unichain:
	./scripts/demo_script.sh

test:
	cd contracts && forge test

coverage:
	cd contracts && forge coverage

frontend-build:
	cd frontend && pnpm install && pnpm build

verify-commits:
	./scripts/verify_commits.sh
