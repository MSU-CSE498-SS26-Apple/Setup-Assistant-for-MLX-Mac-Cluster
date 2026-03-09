//
//  array_mul.py
//  ClusterSetupAssistant
//
//  Created by Marco Antonio de Oliveira Batista on 3/9/26.
//


import mlx.core as mx
import mlx.nn as nn


class PipelineLayer(nn.Module):
    def __init__(self, r: int, s: int, group: mx.distributed.Group, label: str):
        super().__init__()
        self.r = r
        self.s = s
        self.group = group
        self.label = label

    def __call__(self, x: mx.array) -> mx.array:
        if self.r != 0:
            x = mx.distributed.recv_like(x, self.r - 1, group=self.group)
            mx.eval(x)

        output = x * 2
        mx.eval(output)
        print(f"{self.label} Computed {output.tolist()}")

        if self.r != self.s - 1:
            output = mx.distributed.send(output, self.r + 1, group=self.group)
            mx.eval(output)

        output = mx.distributed.all_gather(output, group=self.group)[-output.shape[0]:]
        return output


def main():
    group = mx.distributed.init(backend="ring", strict=True)
    rank = group.rank()
    world_size = group.size()

    label = f"[RANK {rank + 1}/{world_size}]"

    print(f"{label} Starting")

    model = PipelineLayer(r=rank, s=world_size, group=group, label=label)

    x = mx.ones((1, 4))
    result = model(x)
    mx.eval(result)

    if rank == 0:
        print(f"{label} Final result: {result.tolist()}")


if __name__ == "__main__":
    main()
