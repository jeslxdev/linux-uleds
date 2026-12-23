# linux-uleds

Se o programa começar a monitorar `/dev/uleds` antes de criar o LED,
o primeiro valor de brilho pode ficar disponível sem que o `epoll` avise.

O teste compara as duas ordens de registro. Depois do patch, as duas
devem entregar o brilho inicial uma única vez.

## Como testar

Em um Linux x86-64 com GCC, Git e QEMU, rode `bash test.sh`.
O script compila a [mesma revisão do Linux](https://github.com/torvalds/linux/commit/204d9a62039b78714199e4e77b03d07618af1f3e)
com e sem a correção e inicia cada versão no QEMU. Nenhum módulo é
instalado no sistema. As dependências para Ubuntu estão no [workflow](.github/workflows/test.yml).
