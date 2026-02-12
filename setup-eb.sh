#!/bin/bash

# Elastic Beanstalk Setup Script
# Reads configuration from .env file for automated setup

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

print_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

# Load .env file if it exists
if [ -f .env ]; then
    print_info "Loading configuration from .env file..."
    export $(grep -v '^#' .env | xargs)
    print_success "Configuration loaded"
else
    print_warning ".env file not found. Using defaults or interactive mode."
    print_info "Copy .env.example to .env and configure your settings:"
    print_info "  cp .env.example .env"
    print_info "  # Edit .env with your values"
    echo ""
fi

# Set defaults if not in .env
EB_REGION=${EB_REGION:-eu-central-1}
EB_APP_NAME=${EB_APP_NAME:-express-beanstalk}
EB_ENV_NAME=${EB_ENV_NAME:-express-beanstalk-dev}
EB_CNAME_PREFIX=${EB_CNAME_PREFIX:-express-beanstalk-dev}
EB_LOAD_BALANCER_TYPE=${EB_LOAD_BALANCER_TYPE:-2}
EB_SPOT_FLEET=${EB_SPOT_FLEET:-n}
EB_INSTANCE_TYPE=${EB_INSTANCE_TYPE:-t3.micro}
EB_SETUP_SSH=${EB_SETUP_SSH:-n}

# Check if EB CLI is installed
if ! command -v eb >/dev/null 2>&1; then
    print_error "EB CLI not found. Please install it first:"
    print_info "  pip3 install awsebcli"
    print_info "  or: brew install awsebcli"
    exit 1
fi

# Check if AWS credentials are configured
if ! aws sts get-caller-identity >/dev/null 2>&1; then
    print_error "AWS credentials not configured. Please run: aws configure"
    exit 1
fi

print_success "AWS credentials configured"
aws sts get-caller-identity | head -3

echo ""
echo "=========================================="
echo "  Elastic Beanstalk Setup"
echo "=========================================="
echo ""

# Display configuration
print_info "Configuration:"
echo "  Region: $EB_REGION"
echo "  Application: $EB_APP_NAME"
echo "  Environment: $EB_ENV_NAME"
echo "  CNAME Prefix: $EB_CNAME_PREFIX"
echo "  Load Balancer: $EB_LOAD_BALANCER_TYPE (1=classic, 2=application, 3=network)"
echo "  Spot Fleet: $EB_SPOT_FLEET"
echo "  Instance Type: $EB_INSTANCE_TYPE"
echo "  Setup SSH: $EB_SETUP_SSH"
echo ""

# Initialize EB if not already done
if [ -f ".elasticbeanstalk/config.yml" ]; then
    print_info "EB already initialized"
    CURRENT_APP=$(grep "application_name:" .elasticbeanstalk/config.yml | awk '{print $2}' | tr -d '"')
    CURRENT_REGION=$(grep "default_region:" .elasticbeanstalk/config.yml | awk '{print $2}' | tr -d '"')
    print_info "Current app: $CURRENT_APP, region: $CURRENT_REGION"
    
    # Check if we need to reinitialize with new settings
    if [ "$CURRENT_APP" != "$EB_APP_NAME" ] || [ "$CURRENT_REGION" != "$EB_REGION" ]; then
        print_warning "Configuration mismatch. Reinitializing..."
        rm -rf .elasticbeanstalk
        eb init --region "$EB_REGION" "$EB_APP_NAME" --platform "Node.js 20 running on 64bit Amazon Linux 2023"
    fi
else
    print_info "Initializing Elastic Beanstalk..."
    
    if [[ $EB_SETUP_SSH =~ ^[Yy]$ ]]; then
        eb init --region "$EB_REGION" "$EB_APP_NAME" --platform "Node.js 20 running on 64bit Amazon Linux 2023"
    else
        # Non-interactive init (no SSH)
        echo -e "$EB_REGION\n$EB_APP_NAME\nn\n" | eb init --region "$EB_REGION" "$EB_APP_NAME" --platform "Node.js 20 running on 64bit Amazon Linux 2023" 2>/dev/null || \
        eb init --region "$EB_REGION" "$EB_APP_NAME" --platform "Node.js 20 running on 64bit Amazon Linux 2023"
    fi
    
    if [ -f ".elasticbeanstalk/config.yml" ]; then
        print_success "EB initialized successfully"
    else
        print_error "Failed to initialize EB"
        exit 1
    fi
fi

echo ""
print_info "Checking for existing environment..."

# Check if environment already exists
if eb status "$EB_ENV_NAME" >/dev/null 2>&1; then
    print_warning "Environment '$EB_ENV_NAME' already exists"
    eb status "$EB_ENV_NAME"
    echo ""
    read -p "Do you want to deploy updates? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        print_info "Deploying application..."
        eb deploy "$EB_ENV_NAME"
        if [ $? -eq 0 ]; then
            print_success "Deployment complete!"
            echo ""
            read -p "Do you want to open the application? (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                eb open "$EB_ENV_NAME"
            fi
        fi
    fi
    exit 0
fi

# Create environment
print_info "Creating Elastic Beanstalk environment..."
print_info "This will take 5-10 minutes..."
echo ""

# Prepare answers for eb create
# Format: env_name, cname_prefix, load_balancer_type, spot_fleet
CREATE_ANSWERS="$EB_ENV_NAME
$EB_CNAME_PREFIX
$EB_LOAD_BALANCER_TYPE
$EB_SPOT_FLEET
"

# Create environment
echo "$CREATE_ANSWERS" | eb create "$EB_ENV_NAME" \
    --cname "$EB_CNAME_PREFIX" \
    --elb-type application \
    --instance-type "$EB_INSTANCE_TYPE" \
    --platform "Node.js 20 running on 64bit Amazon Linux 2023" \
    --single

if [ $? -eq 0 ]; then
    echo ""
    print_success "Environment created successfully!"
    echo ""
    print_info "Environment details:"
    eb status "$EB_ENV_NAME"
    echo ""
    print_info "Application URL:"
    CNAME=$(eb status "$EB_ENV_NAME" | grep "CNAME:" | awk '{print $2}')
    echo "  http://$CNAME"
    echo ""
    read -p "Do you want to open the application? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        eb open "$EB_ENV_NAME"
    else
        print_info "You can open it later with: eb open $EB_ENV_NAME"
    fi
else
    print_error "Failed to create environment"
    exit 1
fi
