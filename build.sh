build_version=16
adh_version=$(curl -s https://api.github.com/repos/AdguardTeam/AdGuardHome/releases/latest | jq -r .tag_name | sed 's/^v//')
echo "最新AdGuardHome版本: $adh_version"
bin_file="AdGuardHome/app/bin/AdGuardHome"
fnpack_url="https://static2.fnnas.com/fnpack/fnpack-1.3.4-linux-amd64"

declare -A PARAMS

# 默认值
PARAMS[build_all]="false"
PARAMS[build_pre]="false"
#PARAMS[download_proxy_url]="https://gh.llkk.cc"
# amd64 aarch64
PARAMS[arch]="amd64"

# 解析 key=value 格式的参数
for arg in "$@"; do
  if [[ "$arg" == *=* ]]; then
    key="${arg%%=*}"
    value="${arg#*=}"
    PARAMS["$key"]="$value"
  else
    # 处理标志参数
    case "$arg" in
      --pre)
        PARAMS[pre]="true"
        ;;
      *)
        echo "忽略未知参数: $arg"
        ;;
    esac
  fi
done

build_all="${PARAMS[build_all]}"
build_pre="${PARAMS[build_pre]}"
download_proxy_url="${PARAMS[download_proxy_url]}"
arch="${PARAMS[arch]}"
echo "build_all: ${build_all}"
echo "build_pre: ${build_pre}"
echo "download_proxy_url: ${download_proxy_url}"
echo "arch: ${arch}"
echo "fnpack_url: ${fnpack_url}"


# arch 参数使用标准命名 amd64/aarch64；manifest 的 platform 字段沿用 FnPack 约定 x86/arm/risc-v
platform="all"
py_platform="unknown"
os_min_version="1.0.0"
adg_arch_type="unknown"
if [ "${arch}" == "amd64" ]; then
    platform="x86"
    py_platform="manylinux_2_34_x86_64"
    os_min_version="1.1.8"
    adg_arch_type="linux_amd64"
elif [ "${arch}" == "aarch64" ]; then
    platform="arm"
    py_platform="manylinux_2_34_aarch64"
    os_min_version="1.0.2"
    adg_arch_type="linux_arm64"
elif [ "${arch}" == "risc-v" ]; then
    platform="risc-v"
    py_platform="manylinux_2_34_riscv64"
    echo "AdGuardHome不支持riscv64"
    return 1
else
    echo "不支持的 arch 参数： ${arch}，仅支持 amd64, aarch64, risc-v"
    return 1
fi
echo "设置 platform 为: ${platform}"

if [ -f "${bin_file}" ];then 
    # 读已下载的版本
    cuVersion=$(./${bin_file} --version | sed -n 's/AdGuard Home, version v//p')
    echo "已下载源码版本: $cuVersion"
    echo "最新版本: $adh_version"
    if [[ "$cuVersion" < "$adh_version" ]]; then
        echo "已下载源码版本小于最新版本，删除后重新下载"
        rm -rf ${bin_file}
    else
        echo "已下载版本大于等于目标版本，无需重新下载"
    fi
fi
if [ ! -f "${bin_file}" ] || [ "${build_all}" == "true" ]; then
    echo "AdGuardHome 预编译文件不存在: $bin_file, 开始下载预编译版本..."
    download_url="https://github.com/AdguardTeam/AdGuardHome/releases/download/v${adh_version}/AdGuardHome_${adg_arch_type}.tar.gz"
    if [[ -n "${download_proxy_url}" ]]; then
        echo "使用加速下载: ${download_proxy_url}"
        download_url="${download_proxy_url}/${download_url}"
    fi
    echo "下载链接: ${download_url}"
    # download_url="${proxy_url}/${download_url}"
    rm -f AdGuardHome.tar.gz
    wget -O AdGuardHome.tar.gz "${download_url}" || { echo "下载失败，请检查下载地址或网络";  exit 1; }
    echo "下载完成，开始解压文件到 $bin_file 目录"
    mkdir AdGuardHome-dist
    tar -xzf AdGuardHome.tar.gz -C AdGuardHome-dist
    rm -f "$bin_file"
    mv AdGuardHome-dist/AdGuardHome/AdGuardHome "$bin_file"
    # echo "清理下载数据"
    rm -rf AdGuardHome-dist
fi


# 下载py离线依赖
# echo "创建并激活py虚拟环境"
# cd script
# python3 -m venv .venv
# source .venv/bin/activate
# # pip install -r requirements.txt
# # 回写固定版本
# # pip freeze > requirements.txt
# rm -rf wheels
# echo "下载离线包, 使用pip: $(pip --version)"
# pip download -d wheels -r requirements.txt
# cd ../

echo "下载py依赖"
rm -rf script/wheels 
pip download \
    --only-binary=:all: \
    --platform $py_platform \
    --python-version 311 \
    -r script/requirements.txt \
    -d script/wheels 
    
# 下载 wheel 到本地
app_script_path="AdGuardHome/app/script/"
rm -rf "${app_script_path}"
echo "写入脚本到app"
rm -rf  "${app_script_path}"
rsync -a --exclude='.venv'  script/  "${app_script_path}"

fpk_version="${adh_version}-${build_version}"
if [ "$build_pre" == 'true' ];then
    # 追加修订号 r：分钟级时间戳取后 6 位（实测 999999 可过、8 位报错，保守限制在 6 位内）
    cur_time=$(( $(date +%s) / 60 % 1000000 ))
    echo "当前时间：$cur_time"
    fpk_version="${fpk_version}-${cur_time}"
fi
sed -i "s|^[[:space:]]*version[[:space:]]*=.*|version=${fpk_version}|" 'AdGuardHome/manifest'
echo "设置 manifest 的 version 为: ${fpk_version}"
sed -i "s|^[[:space:]]*platform[[:space:]]*=.*|platform=${platform}|" 'AdGuardHome/manifest'
echo "设置 manifest 的 platform 为: ${platform}"
sed -i "s|^[[:space:]]*os_min_version[[:space:]]*=.*|os_min_version=${os_min_version}|" 'AdGuardHome/manifest'
echo "设置 manifest 的 os_min_version 为: ${os_min_version}"

# jq ".[0].items |= map(if .field == \"adg_version\" then .initValue = \"$adh_version\" else . end)" AdGuardHome/wizard/config > temp.json \
#   && mv temp.json AdGuardHome/wizard/config
# echo "更新config向导中的AdGuardHome版本号为: ${adh_version}"
# jq ".[0].items[0].initValue = \"$adh_version\" \
#   | .[0].items[0].rules[0].required = true \
#   | .[0].items[0].rules[0].message = \"请输入AdGuardHome版本\"" \
#   AdGuardHome/wizard/upgrade > temp.json && mv temp.json AdGuardHome/wizard/upgrade
# echo "更新upgrade向导中的AdGuardHome版本号为: ${adh_version}"

echo "开始打包 AdGuardHome.fpk"
# 检查签名证书与密钥文件是否存在，缺失则中止
if [ ! -f "./developer.key" ] || [ ! -f "./developer.crt" ]; then
    echo "错误：缺少签名文件 ./developer.key 或 ./developer.crt"
    exit 1
fi

# 当前目录没有 fnpack 可执行文件时，下载并重命名为 fnpack
if [ ! -x "./fnpack" ]; then
    echo "未找到本地 fnpack，开始下载: ${fnpack_url}"
    wget -O "fnpack" "${fnpack_url}"
    if [ ! -f "./fnpack" ]; then
        echo "下载 fnpack 失败"
        exit 1
    fi
    chmod +x "./fnpack"
fi

# 导入签名证书
./fnpack cert import -key ./developer.key -crt ./developer.crt

# 打包生成 AdGuardHome.fpk（appname 即产物文件名）
./fnpack build --directory AdGuardHome/ || { echo "打包失败"; exit 1; }

fpk_name="AdGuardHome-${fpk_version}-${arch}.fpk"
rm -f "${fpk_name}"
if [ ! -f "AdGuardHome.fpk" ]; then
    echo "错误：未生成 AdGuardHome.fpk"
    ls -la
    exit 1
fi
mv AdGuardHome.fpk "${fpk_name}"
echo "打包完成: ${fpk_name}"